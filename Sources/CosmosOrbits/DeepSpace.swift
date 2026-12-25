import Foundation

/// The part of SGP4 for orbits of 225 minutes or more, where the Sun and Moon matter, and for those that keep meeting the
/// same bumps of Earth's gravity: once a day (geosynchronous) or twice (such as Molniya and GPS orbits). See `SGP4`.
struct DeepSpace: Sendable {
    private enum Resonance { case none, daily, halfDaily }

    /// The pull of the Sun or the Moon.
    private struct Pull {
        var e2 = 0.0, e3 = 0.0, i2 = 0.0, i3 = 0.0, l2 = 0.0, l3 = 0.0, l4 = 0.0, gh2 = 0.0, gh3 = 0.0, gh4 = 0.0, h2 = 0.0, h3 = 0.0
        /// Where it stands at the epoch, how fast it moves and how round its orbit is.
        var phase = 0.0, rate = 0.0, eccentricity = 0.0

        /// Changes of eccentricity, inclination, mean anomaly, perigee and node.
        func changes(at t: Double) -> (e: Double, i: Double, l: Double, gh: Double, h: Double) {
            let zm = phase + rate * t, zf = zm + 2 * eccentricity * sin(zm), sinzf = sin(zf)
            let f2 = 0.5 * sinzf * sinzf - 0.25, f3 = -0.5 * sinzf * cos(zf)
            return (e2 * f2 + e3 * f3, i2 * f2 + i3 * f3, l2 * f2 + l3 * f3 + l4 * sinzf, gh2 * f2 + gh3 * f3 + gh4 * sinzf, h2 * f2 + h3 * f3)
        }
    }

    /// Earth's rotation in radians per minute.
    private static let rptim = 4.37526908801129966e-3
    private static let solarRate = 1.19459e-5, lunarRate = 1.5835218e-4
    private static let solarEccentricity = 0.01675, lunarEccentricity = 0.05490

    private let sun, moon: Pull
    private let dedt, didt, dmdt, dnodt, domdt: Double
    private let resonance: Resonance
    private var d = (d2201: 0.0, d2211: 0.0, d3210: 0.0, d3222: 0.0, d4410: 0.0, d4422: 0.0, d5220: 0.0, d5232: 0.0, d5421: 0.0, d5433: 0.0)
    private var del = (0.0, 0.0, 0.0)
    private var xfact = 0.0, xlamo = 0.0
    private let gsto, no, argpo, argpdot: Double

    init(epoch: Double, ecco: Double, argpo: Double, inclo: Double, nodeo: Double, mo: Double, no: Double, mdot: Double, nodedot: Double, argpdot: Double) {
        self.no = no
        self.argpo = argpo
        self.argpdot = argpdot
        gsto = Self.siderealTime(julianDate: epoch + 2_433_281.5)

        let twoPi = SGP4.twoPi, emsq = ecco * ecco, betasq = 1 - emsq, rtemsq = betasq.squareRoot()
        let snodm = sin(nodeo), cnodm = cos(nodeo), sinomm = sin(argpo), cosomm = cos(argpo), sinim = sin(inclo), cosim = cos(inclo)
        let day = epoch + 18_261.5
        let xnodce = fmod(4.5236020 - 9.2422029e-4 * day, twoPi), stem = sin(xnodce), ctem = cos(xnodce)
        let zcosil = 0.91375164 - 0.03568096 * ctem, zsinil = (1 - zcosil * zcosil).squareRoot()
        let zsinhl = 0.089683511 * stem / zsinil, zcoshl = (1 - zsinhl * zsinhl).squareRoot()
        let gam = 5.8351514 + 0.0019443680 * day
        let zx = gam + atan2(0.39785416 * stem / zsinil, zcoshl * ctem + 0.91744867 * zsinhl * stem) - xnodce

        struct Terms {
            var s1 = 0.0, s2 = 0.0, s3 = 0.0, s4 = 0.0, s5 = 0.0, s6 = 0.0, s7 = 0.0
            var z1 = 0.0, z2 = 0.0, z3 = 0.0, z11 = 0.0, z12 = 0.0, z13 = 0.0, z21 = 0.0, z22 = 0.0, z23 = 0.0, z31 = 0.0, z32 = 0.0, z33 = 0.0
        }
        func terms(cosg: Double, sing: Double, cosi: Double, sini: Double, cosh: Double, sinh: Double, strength: Double) -> Terms {
            let a1 = cosg * cosh + sing * cosi * sinh, a3 = -sing * cosh + cosg * cosi * sinh
            let a7 = -cosg * sinh + sing * cosi * cosh, a8 = sing * sini, a9 = sing * sinh + cosg * cosi * cosh, a10 = cosg * sini
            let a2 = cosim * a7 + sinim * a8, a4 = cosim * a9 + sinim * a10, a5 = -sinim * a7 + cosim * a8, a6 = -sinim * a9 + cosim * a10
            let x1 = a1 * cosomm + a2 * sinomm, x2 = a3 * cosomm + a4 * sinomm, x3 = -a1 * sinomm + a2 * cosomm, x4 = -a3 * sinomm + a4 * cosomm
            let x5 = a5 * sinomm, x6 = a6 * sinomm, x7 = a5 * cosomm, x8 = a6 * cosomm
            var r = Terms()
            r.z31 = 12 * x1 * x1 - 3 * x3 * x3
            r.z32 = 24 * x1 * x2 - 6 * x3 * x4
            r.z33 = 12 * x2 * x2 - 3 * x4 * x4
            r.z1 = 3 * (a1 * a1 + a2 * a2) + r.z31 * emsq
            r.z2 = 6 * (a1 * a3 + a2 * a4) + r.z32 * emsq
            r.z3 = 3 * (a3 * a3 + a4 * a4) + r.z33 * emsq
            r.z11 = -6 * a1 * a5 + emsq * (-24 * x1 * x7 - 6 * x3 * x5)
            r.z12 = -6 * (a1 * a6 + a3 * a5) + emsq * (-24 * (x2 * x7 + x1 * x8) - 6 * (x3 * x6 + x4 * x5))
            r.z13 = -6 * a3 * a6 + emsq * (-24 * x2 * x8 - 6 * x4 * x6)
            r.z21 = 6 * a2 * a5 + emsq * (24 * x1 * x5 - 6 * x3 * x7)
            r.z22 = 6 * (a4 * a5 + a2 * a6) + emsq * (24 * (x2 * x5 + x1 * x6) - 6 * (x4 * x7 + x3 * x8))
            r.z23 = 6 * a4 * a6 + emsq * (24 * x2 * x6 - 6 * x4 * x8)
            r.z1 = r.z1 + r.z1 + betasq * r.z31
            r.z2 = r.z2 + r.z2 + betasq * r.z32
            r.z3 = r.z3 + r.z3 + betasq * r.z33
            r.s3 = strength / no
            r.s2 = -0.5 * r.s3 / rtemsq
            r.s4 = r.s3 * rtemsq
            r.s1 = -15 * ecco * r.s4
            r.s5 = x1 * x3 + x2 * x4
            r.s6 = x2 * x3 + x1 * x4
            r.s7 = x2 * x4 - x1 * x3
            return r
        }
        func pull(_ r: Terms, phase: Double, rate: Double, eccentricity: Double) -> Pull {
            Pull(e2: 2 * r.s1 * r.s6, e3: 2 * r.s1 * r.s7, i2: 2 * r.s2 * r.z12, i3: 2 * r.s2 * (r.z13 - r.z11),
                 l2: -2 * r.s3 * r.z2, l3: -2 * r.s3 * (r.z3 - r.z1), l4: -2 * r.s3 * (-21 - 9 * emsq) * eccentricity,
                 gh2: 2 * r.s4 * r.z32, gh3: 2 * r.s4 * (r.z33 - r.z31), gh4: -18 * r.s4 * eccentricity,
                 h2: -2 * r.s2 * r.z22, h3: -2 * r.s2 * (r.z23 - r.z21), phase: phase, rate: rate, eccentricity: eccentricity)
        }
        let s = terms(cosg: 0.1945905, sing: -0.98088458, cosi: 0.91744867, sini: 0.39785416, cosh: cnodm, sinh: snodm, strength: 2.9864797e-6)
        let l = terms(cosg: cos(zx), sing: sin(zx), cosi: zcosil, sini: zsinil, cosh: zcoshl * cnodm + zsinhl * snodm, sinh: snodm * zcoshl - cnodm * zsinhl,
                      strength: 4.7968065e-7)
        sun = pull(s, phase: fmod(6.2565837 + 0.017201977 * day, twoPi), rate: Self.solarRate, eccentricity: Self.solarEccentricity)
        moon = pull(l, phase: fmod(4.7199672 + 0.22997150 * day - gam, twoPi), rate: Self.lunarRate, eccentricity: Self.lunarEccentricity)

        // Steady changes from both.
        let isFlat = inclo < 5.2359877e-2 || inclo > .pi - 5.2359877e-2, zns = Self.solarRate, znl = Self.lunarRate
        let shs = isFlat ? 0 : -zns * s.s2 * (s.z21 + s.z23), shll = isFlat ? 0 : -znl * l.s2 * (l.z21 + l.z23)
        dedt = s.s1 * zns * s.s5 + l.s1 * znl * l.s5
        didt = s.s2 * zns * (s.z11 + s.z13) + l.s2 * znl * (l.z11 + l.z13)
        dmdt = -zns * s.s3 * (s.z1 + s.z3 - 14 - 6 * emsq) - znl * l.s3 * (l.z1 + l.z3 - 14 - 6 * emsq)
        let turn = sinim != 0 ? (shs + shll) / sinim : 0
        dnodt = turn
        domdt = s.s4 * zns * (s.z31 + s.z33 - 6) + l.s4 * znl * (l.z31 + l.z33 - 6) - cosim * turn

        let aonv = pow(no / SGP4.ke, 2.0 / 3), theta = fmod(gsto, twoPi), cosisq = cosim * cosim
        if no > 0.0034906585, no < 0.0052359877 {
            resonance = .daily
            let g200 = 1 + emsq * (-2.5 + 0.8125 * emsq), g310 = 1 + 2 * emsq, g300 = 1 + emsq * (-6 + 6.60937 * emsq)
            let f220 = 0.75 * (1 + cosim) * (1 + cosim), f311 = 0.9375 * sinim * sinim * (1 + 3 * cosim) - 0.75 * (1 + cosim), f330 = 1.875 * pow(1 + cosim, 3)
            let base = 3 * no * no * aonv * aonv
            del = (base * f311 * g310 * 2.1460748e-6 * aonv, 2 * base * f220 * g200 * 1.7891679e-6, 3 * base * f330 * g300 * 2.2123015e-7 * aonv)
            xlamo = fmod(mo + nodeo + argpo - theta, twoPi)
            xfact = mdot + argpdot + nodedot - Self.rptim + dmdt + domdt + dnodt - no
        } else if no >= 8.26e-3, no <= 9.24e-3, ecco >= 0.5 {
            resonance = .halfDaily
            let em = ecco, eoc = em * emsq
            func cubic(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { a + b * em + c * emsq + d * eoc }
            let isRounder = em <= 0.65, isRoundish = em < 0.7
            let g201 = -0.306 - (em - 0.64) * 0.440
            let g211 = isRounder ? cubic(3.616, -13.2470, 16.2900, 0) : cubic(-72.099, 331.819, -508.738, 266.724)
            let g310 = isRounder ? cubic(-19.302, 117.3900, -228.4190, 156.5910) : cubic(-346.844, 1_582.851, -2_415.925, 1_246.113)
            let g322 = isRounder ? cubic(-18.9068, 109.7927, -214.6334, 146.5816) : cubic(-342.585, 1_554.908, -2_366.899, 1_215.972)
            let g410 = isRounder ? cubic(-41.122, 242.6940, -471.0940, 313.9530) : cubic(-1_052.797, 4_758.686, -7_193.992, 3_651.957)
            let g422 = isRounder ? cubic(-146.407, 841.8800, -1_629.014, 1_083.4350) : cubic(-3_581.690, 16_178.110, -24_462.770, 12_422.520)
            let g520 = isRounder ? cubic(-532.114, 3_017.977, -5_740.032, 3_708.2760)
                : em > 0.715 ? cubic(-5_149.66, 29_936.92, -54_087.36, 31_324.56) : cubic(1_464.74, -4_664.75, 3_763.64, 0)
            let g533 = isRoundish ? cubic(-919.22770, 4_988.6100, -9_064.7700, 5_542.21) : cubic(-37_995.780, 161_616.52, -229_838.20, 109_377.94)
            let g521 = isRoundish ? cubic(-822.71072, 4_568.6173, -8_491.4146, 5_337.524) : cubic(-51_752.104, 218_913.95, -309_468.16, 146_349.42)
            let g532 = isRoundish ? cubic(-853.66600, 4_690.2500, -8_624.7700, 5_341.4) : cubic(-40_023.880, 170_470.89, -242_699.48, 115_605.82)

            let sini2 = sinim * sinim
            let f220 = 0.75 * (1 + 2 * cosim + cosisq), f221 = 1.5 * sini2
            let f321 = 1.875 * sinim * (1 - 2 * cosim - 3 * cosisq), f322 = -1.875 * sinim * (1 + 2 * cosim - 3 * cosisq)
            let f441 = 35 * sini2 * f220, f442 = 39.3750 * sini2 * sini2
            let f522 = 9.84375 * sinim * (sini2 * (1 - 2 * cosim - 5 * cosisq) + 0.33333333 * (-2 + 4 * cosim + 6 * cosisq))
            let f523 = sinim * (4.92187512 * sini2 * (-2 - 4 * cosim + 10 * cosisq) + 6.56250012 * (1 + 2 * cosim - 3 * cosisq))
            let f542 = 29.53125 * sinim * (2 - 8 * cosim + cosisq * (-12 + 8 * cosim + 10 * cosisq))
            let f543 = 29.53125 * sinim * (-2 - 8 * cosim + cosisq * (12 + 8 * cosim - 10 * cosisq))

            var temp1 = 3 * no * no * aonv * aonv
            d.d2201 = temp1 * 1.7891679e-6 * f220 * g201
            d.d2211 = temp1 * 1.7891679e-6 * f221 * g211
            temp1 *= aonv
            d.d3210 = temp1 * 3.7393792e-7 * f321 * g310
            d.d3222 = temp1 * 3.7393792e-7 * f322 * g322
            temp1 *= aonv
            d.d4410 = 2 * temp1 * 7.3636953e-9 * f441 * g410
            d.d4422 = 2 * temp1 * 7.3636953e-9 * f442 * g422
            temp1 *= aonv
            d.d5220 = temp1 * 1.1428639e-7 * f522 * g520
            d.d5232 = temp1 * 1.1428639e-7 * f523 * g532
            d.d5421 = 2 * temp1 * 2.1765803e-9 * f542 * g521
            d.d5433 = 2 * temp1 * 2.1765803e-9 * f543 * g533
            xlamo = fmod(mo + nodeo + nodeo - theta - theta, twoPi)
            xfact = mdot + dmdt + 2 * (nodedot + dnodt - Self.rptim) - no
        } else {
            resonance = .none
        }
    }

    func applySlowChanges(at t: Double, em: inout Double, argpm: inout Double, inclm: inout Double, mm: inout Double, nodem: inout Double, nm: inout Double) {
        em += dedt * t
        inclm += didt * t
        argpm += domdt * t
        nodem += dnodt * t
        mm += dmdt * t
        guard resonance != .none else { return }

        // Follow the resonance in steps of half a day, always starting from the epoch, so that the result depends on nothing else.
        let step = t < 0 ? -720.0 : 720.0
        var atime = 0.0, xli = xlamo, xni = no
        while true {
            let (xndt, xnddt, xldot) = resonantPull(xli: xli, xni: xni, atime: atime)
            guard abs(t - atime) >= 720 else {
                let ft = t - atime, theta = fmod(gsto + t * Self.rptim, SGP4.twoPi)
                nm = xni + xndt * ft + xnddt * ft * ft * 0.5
                let xl = xli + xldot * ft + xndt * ft * ft * 0.5
                mm = resonance == .daily ? xl - nodem - argpm + theta : xl - 2 * nodem + 2 * theta
                return
            }
            xli += xldot * step + xndt * 259_200
            xni += xndt * step + xnddt * 259_200
            atime += step
        }
    }

    private func resonantPull(xli: Double, xni: Double, atime: Double) -> (xndt: Double, xnddt: Double, xldot: Double) {
        let xldot = xni + xfact
        if resonance == .daily {
            let a = xli - 0.13130908, b = 2 * (xli - 2.8843198), c = 3 * (xli - 0.37448087)
            return (del.0 * sin(a) + del.1 * sin(b) + del.2 * sin(c), (del.0 * cos(a) + 2 * del.1 * cos(b) + 3 * del.2 * cos(c)) * xldot, xldot)
        }
        let g22 = 5.7686396, g32 = 0.95240898, g44 = 1.8014998, g52 = 1.0508330, g54 = 4.4108898
        let xomi = argpo + argpdot * atime, x2omi = xomi + xomi, x2li = xli + xli
        let single = [(d.d2201, x2omi + xli - g22), (d.d2211, xli - g22), (d.d3210, xomi + xli - g32), (d.d3222, -xomi + xli - g32),
                      (d.d5220, xomi + xli - g52), (d.d5232, -xomi + xli - g52)]
        let double = [(d.d4410, x2omi + x2li - g44), (d.d4422, x2li - g44), (d.d5421, xomi + x2li - g54), (d.d5433, -xomi + x2li - g54)]
        let xndt = single.reduce(0) { $0 + $1.0 * sin($1.1) } + double.reduce(0) { $0 + $1.0 * sin($1.1) }
        let xnddt = single.reduce(0) { $0 + $1.0 * cos($1.1) } + 2 * double.reduce(0) { $0 + $1.0 * cos($1.1) }
        return (xndt, xnddt * xldot, xldot)
    }

    func applyPeriodicChanges(at t: Double, ep: inout Double, inclp: inout Double, nodep: inout Double, argpp: inout Double, mp: inout Double) {
        let a = sun.changes(at: t), b = moon.changes(at: t)
        let pinc = a.i + b.i, pl = a.l + b.l, pgh = a.gh + b.gh, ph = a.h + b.h
        inclp += pinc
        ep += a.e + b.e
        let sinip = sin(inclp), cosip = cos(inclp)
        if inclp >= 0.2 {
            argpp += pgh - cosip * ph / sinip
            nodep += ph / sinip
            mp += pl
        } else {
            // Close to the equator the node is poorly defined, so work with components instead (Lyddane).
            let sinop = sin(nodep), cosop = cos(nodep)
            let alfdp = sinip * sinop + ph * cosop + pinc * cosip * sinop, betdp = sinip * cosop - ph * sinop + pinc * cosip * cosop
            // The makers of the elements count this angle from 0 to 360°. Their choice is kept, because the elements are fitted to it.
            func positive(_ angle: Double) -> Double { angle < 0 ? angle + SGP4.twoPi : angle }
            nodep = positive(fmod(nodep, SGP4.twoPi))
            let xls = mp + argpp + cosip * nodep + pl + pgh - pinc * nodep * sinip, before = nodep
            nodep = positive(atan2(alfdp, betdp))
            if abs(before - nodep) > .pi { nodep += nodep < before ? SGP4.twoPi : -SGP4.twoPi }
            mp += pl
            argpp = xls - mp - cosip * nodep
        }
    }

    /// Greenwich mean sidereal time as SGP4 expects it, in radians.
    static func siderealTime(julianDate: Double) -> Double {
        let t = (julianDate - 2_451_545) / 36_525
        let seconds = -6.2e-6 * t * t * t + 0.093104 * t * t + (876_600 * 3_600 + 8_640_184.812866) * t + 67_310.54841
        let angle = fmod(seconds * .pi / 180 / 240, SGP4.twoPi)
        return angle < 0 ? angle + SGP4.twoPi : angle
    }
}
