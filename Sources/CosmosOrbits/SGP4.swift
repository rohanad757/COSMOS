import Foundation
import simd

/// Predicts where a satellite is from its `MeanElements`.
///
/// This is the theory that the elements are made for, in the form published by Vallado, Crawford, Hujsak and Kelso in
/// "Revisiting Spacetrack Report #3" (AIAA 2006-6753), with the WGS 72 constants it requires. The short names follow
/// that paper, so that the two can be compared line by line. Lengths are in Earth radii and times in minutes until the end.
///
/// Expect errors of about a kilometre at the epoch, growing by one to three kilometres a day in low orbits.
public struct SGP4: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case unusableElements
        /// The orbit no longer describes anything real this far from its epoch.
        case outOfRange
        /// The satellite would be below the ground: it has come down.
        case decayed
    }

    public struct State: Equatable, Sendable {
        /// Kilometres from Earth's centre, on the axes of the true equator and mean equinox of date (TEME).
        public var position: SIMD3<Double>
        /// Kilometres per second.
        public var velocity: SIMD3<Double>
    }

    // WGS 72
    static let earthRadius = 6_378.135
    static let ke = 60 / (earthRadius * earthRadius * earthRadius / 398_600.8).squareRoot()
    static let j2 = 0.001082616, j3 = -0.00000253881, j4 = -0.00000165597
    static let j3oj2 = j3 / j2
    static let twoPi = 2 * Double.pi

    public let elements: MeanElements

    // At the epoch, in radians and radians per minute.
    private let ecco, argpo, inclo, mo, nodeo, no: Double
    private let bstar: Double
    // How the orbit changes slowly.
    private let mdot, argpdot, nodedot, nodecf: Double
    private let cc1, cc4, cc5, t2cof: Double
    private let d2, d3, d4, t3cof, t4cof, t5cof: Double
    private let omgcof, xmcof, eta, delmo, sinmao: Double
    private let aycof, xlcof, con41, x1mth2, x7thm1: Double
    /// Whether to leave out the finer effects of drag: very low orbits and those above 225 minutes.
    private let isSimple: Bool
    private let deepSpace: DeepSpace?

    public init(_ elements: MeanElements) throws(Failure) {
        self.elements = elements
        let radians = Double.pi / 180
        ecco = elements.eccentricity
        argpo = elements.argumentOfPerigee * radians
        inclo = elements.inclination * radians
        mo = elements.meanAnomaly * radians
        nodeo = elements.ascendingNode * radians
        bstar = elements.drag
        let noKozai = elements.meanMotion * Self.twoPi / 1_440
        guard noKozai > 0, noKozai.isFinite, (0..<1).contains(ecco), (0...Double.pi).contains(inclo), [argpo, mo, nodeo, bstar].allSatisfy(\.isFinite) else { throw .unusableElements }

        // Recover the original mean motion and semi-major axis.
        let eccsq = ecco * ecco, omeosq = 1 - eccsq, rteosq = omeosq.squareRoot()
        let cosio = cos(inclo), cosio2 = cosio * cosio, sinio = sin(inclo)
        let ak = pow(Self.ke / noKozai, 2.0 / 3)
        let d1 = 0.75 * Self.j2 * (3 * cosio2 - 1) / (rteosq * omeosq)
        var del = d1 / (ak * ak)
        let adel = ak * (1 - del * del - del * (1.0 / 3 + 134 * del * del / 81))
        del = d1 / (adel * adel)
        no = noKozai / (1 + del)
        let ao = pow(Self.ke / no, 2.0 / 3)
        let po = ao * omeosq, posq = po * po, con42 = 1 - 5 * cosio2
        con41 = -con42 - cosio2 - cosio2
        let rp = ao * (1 - ecco)
        guard no > 0, rp > 0, rp.isFinite else { throw .unusableElements }

        // The density of the air depends on the height of the perigee.
        var sfour = 78 / Self.earthRadius + 1, qzms24 = pow((120 - 78) / Self.earthRadius, 4)
        let perigee = (rp - 1) * Self.earthRadius
        if perigee < 156 {
            sfour = perigee < 98 ? 20 : perigee - 78
            qzms24 = pow((120 - sfour) / Self.earthRadius, 4)
            sfour = sfour / Self.earthRadius + 1
        }
        let pinvsq = 1 / posq, tsi = 1 / (ao - sfour)
        eta = ao * ecco * tsi
        let etasq = eta * eta, eeta = ecco * eta, psisq = abs(1 - etasq)
        let coef = qzms24 * pow(tsi, 4), coef1 = coef / pow(psisq, 3.5)
        let cc2 = coef1 * no * (ao * (1 + 1.5 * etasq + eeta * (4 + etasq)) + 0.375 * Self.j2 * tsi / psisq * con41 * (8 + 3 * etasq * (8 + etasq)))
        cc1 = bstar * cc2
        let cc3 = ecco > 1e-4 ? -2 * coef * tsi * Self.j3oj2 * no * sinio / ecco : 0
        x1mth2 = 1 - cosio2
        let inner = -3 * con41 * (1 - 2 * eeta + etasq * (1.5 - 0.5 * eeta)) + 0.75 * x1mth2 * (2 * etasq - eeta * (1 + etasq)) * cos(2 * argpo)
        cc4 = 2 * no * coef1 * ao * omeosq * (eta * (2 + 0.5 * etasq) + ecco * (0.5 + 2 * etasq) - Self.j2 * tsi / (ao * psisq) * inner)
        cc5 = 2 * coef1 * ao * omeosq * (1 + 2.75 * (etasq + eeta) + eeta * etasq)

        // Earth is not a ball, which turns the orbit.
        let cosio4 = cosio2 * cosio2
        let temp1 = 1.5 * Self.j2 * pinvsq * no, temp2 = 0.5 * temp1 * Self.j2 * pinvsq, temp3 = -0.46875 * Self.j4 * pinvsq * pinvsq * no
        mdot = no + 0.5 * temp1 * rteosq * con41 + 0.0625 * temp2 * rteosq * (13 - 78 * cosio2 + 137 * cosio4)
        argpdot = -0.5 * temp1 * con42 + 0.0625 * temp2 * (7 - 114 * cosio2 + 395 * cosio4) + temp3 * (3 - 36 * cosio2 + 49 * cosio4)
        let xhdot1 = -temp1 * cosio
        nodedot = xhdot1 + (0.5 * temp2 * (4 - 19 * cosio2) + 2 * temp3 * (3 - 7 * cosio2)) * cosio
        omgcof = bstar * cc3 * cos(argpo)
        xmcof = ecco > 1e-4 ? -2.0 / 3 * coef * bstar / eeta : 0
        nodecf = 3.5 * omeosq * xhdot1 * cc1
        t2cof = 1.5 * cc1
        (aycof, xlcof) = Self.longPeriod(sinio, cosio)
        delmo = pow(1 + eta * cos(mo), 3)
        sinmao = sin(mo)
        x7thm1 = 7 * cosio2 - 1

        if Self.twoPi / no >= 225 {
            let days = elements.epoch.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_433_281.5
            deepSpace = DeepSpace(epoch: days, ecco: ecco, argpo: argpo, inclo: inclo, nodeo: nodeo, mo: mo, no: no, mdot: mdot, nodedot: nodedot, argpdot: argpdot)
        } else {
            deepSpace = nil
        }
        isSimple = deepSpace != nil || rp < 220 / Self.earthRadius + 1
        if isSimple {
            (d2, d3, d4, t3cof, t4cof, t5cof) = (0, 0, 0, 0, 0, 0)
        } else {
            let cc1sq = cc1 * cc1
            d2 = 4 * ao * tsi * cc1sq
            let temp = d2 * tsi * cc1 / 3
            d3 = (17 * ao + sfour) * temp
            d4 = 0.5 * temp * ao * tsi * (221 * ao + 31 * sfour) * cc1
            t3cof = d2 + 2 * cc1sq
            t4cof = 0.25 * (3 * d3 + cc1 * (12 * d2 + 10 * cc1sq))
            t5cof = 0.2 * (3 * d4 + 12 * cc1 * d3 + 6 * d2 * d2 + 15 * cc1sq * (2 * d2 + cc1sq))
        }
    }

    private static func longPeriod(_ sine: Double, _ cosine: Double) -> (aycof: Double, xlcof: Double) {
        // An orbit exactly against Earth's rotation would divide by zero.
        let divisor = abs(cosine + 1) > 1.5e-12 ? 1 + cosine : 1.5e-12
        return (-0.5 * j3oj2 * sine, -0.25 * j3oj2 * sine * (3 + 5 * cosine) / divisor)
    }

    public func state(at date: Date) throws(Failure) -> State { try state(minutes: date.timeIntervalSince(elements.epoch) / 60) }

    /// `t` counts from the epoch and may be negative.
    public func state(minutes t: Double) throws(Failure) -> State {
        guard t.isFinite else { throw .outOfRange }
        // Slow changes from Earth's shape and from drag.
        let xmdf = mo + mdot * t, argpdf = argpo + argpdot * t, t2 = t * t
        var argpm = argpdf, mm = xmdf, nodem = nodeo + nodedot * t + nodecf * t2
        var tempa = 1 - cc1 * t, tempe = bstar * cc4 * t, templ = t2cof * t2
        if !isSimple {
            let drift = omgcof * t + xmcof * (pow(1 + eta * cos(xmdf), 3) - delmo)
            mm = xmdf + drift
            argpm = argpdf - drift
            let t3 = t2 * t, t4 = t3 * t
            tempa -= d2 * t2 + d3 * t3 + d4 * t4
            tempe += bstar * cc5 * (sin(mm) - sinmao)
            templ += t3cof * t3 + t4 * (t4cof + t * t5cof)
        }
        var nm = no, em = ecco, inclm = inclo
        deepSpace?.applySlowChanges(at: t, em: &em, argpm: &argpm, inclm: &inclm, mm: &mm, nodem: &nodem, nm: &nm)
        guard nm > 0 else { throw .outOfRange }
        let am = pow(Self.ke / nm, 2.0 / 3) * tempa * tempa
        nm = Self.ke / pow(am, 1.5)
        em -= tempe
        guard em < 1, em >= -0.001, am.isFinite, nm.isFinite else { throw .outOfRange }
        em = max(em, 1e-6)
        mm += no * templ
        var xlm = mm + argpm + nodem
        nodem = fmod(nodem, Self.twoPi)
        argpm = fmod(argpm, Self.twoPi)
        xlm = fmod(xlm, Self.twoPi)
        mm = fmod(xlm - argpm - nodem, Self.twoPi)

        // The Sun and Moon pull high satellites to and fro.
        var ep = em, xincp = inclm, argpp = argpm, nodep = nodem, mp = mm
        var (aycof, xlcof, con41, x1mth2, x7thm1) = (aycof, xlcof, con41, x1mth2, x7thm1)
        if let deepSpace {
            deepSpace.applyPeriodicChanges(at: t, ep: &ep, inclp: &xincp, nodep: &nodep, argpp: &argpp, mp: &mp)
            if xincp < 0 {
                xincp = -xincp
                nodep += .pi
                argpp -= .pi
            }
            guard (0...1).contains(ep) else { throw .outOfRange }
        }
        let sinip = sin(xincp), cosip = cos(xincp)
        if deepSpace != nil {
            (aycof, xlcof) = Self.longPeriod(sinip, cosip)
            let cosisq = cosip * cosip
            con41 = 3 * cosisq - 1
            x1mth2 = 1 - cosisq
            x7thm1 = 7 * cosisq - 1
        }

        // Kepler's equation, with the effect of Earth's pear shape.
        let axnl = ep * cos(argpp), scale = 1 / (am * (1 - ep * ep)), aynl = ep * sin(argpp) + scale * aycof
        let xl = mp + argpp + nodep + scale * xlcof * axnl, u = fmod(xl - nodep, Self.twoPi)
        var eo1 = u, sineo1 = 0.0, coseo1 = 0.0
        for _ in 0..<10 {
            sineo1 = sin(eo1)
            coseo1 = cos(eo1)
            let step = (u - aynl * coseo1 + axnl * sineo1 - eo1) / (1 - coseo1 * axnl - sineo1 * aynl)
            eo1 += min(0.95, max(-0.95, step))
            if abs(step) < 1e-12 { break }
        }

        // Changes within one revolution.
        let ecose = axnl * coseo1 + aynl * sineo1, esine = axnl * sineo1 - aynl * coseo1, el2 = axnl * axnl + aynl * aynl, pl = am * (1 - el2)
        guard pl >= 0, pl.isFinite else { throw .outOfRange }
        let rl = am * (1 - ecose), rdotl = am.squareRoot() * esine / rl, rvdotl = pl.squareRoot() / rl, betal = (1 - el2).squareRoot()
        let share = esine / (1 + betal)
        let sinu = am / rl * (sineo1 - aynl - axnl * share), cosu = am / rl * (coseo1 - axnl + aynl * share)
        let sin2u = (cosu + cosu) * sinu, cos2u = 1 - 2 * sinu * sinu
        let temp1 = 0.5 * Self.j2 / pl, temp2 = temp1 / pl
        let mrt = rl * (1 - 1.5 * temp2 * betal * con41) + 0.5 * temp1 * x1mth2 * cos2u
        let su = atan2(sinu, cosu) - 0.25 * temp2 * x7thm1 * sin2u
        let xnode = nodep + 1.5 * temp2 * cosip * sin2u, xinc = xincp + 1.5 * temp2 * cosip * sinip * cos2u
        let mvt = rdotl - nm * temp1 * x1mth2 * sin2u / Self.ke, rvdot = rvdotl + nm * temp1 * (x1mth2 * cos2u + 1.5 * con41) / Self.ke
        guard mrt >= 1 else { throw .decayed }

        let across = SIMD3(-sin(xnode) * cos(xinc), cos(xnode) * cos(xinc), sin(xinc)), along = SIMD3(cos(xnode), sin(xnode), 0)
        let up = across * sin(su) + along * cos(su), ahead = across * cos(su) - along * sin(su)
        return State(position: up * (mrt * Self.earthRadius), velocity: (up * mvt + ahead * rvdot) * (Self.earthRadius * Self.ke / 60))
    }
}
