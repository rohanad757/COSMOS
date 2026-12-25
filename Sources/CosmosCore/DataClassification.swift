/// How a displayed value or visualization came to exist. Everything COSMOS shows carries one of these.
public enum DataClassification: String, CaseIterable, Sendable, Codable {
    case directObservation
    case catalogueMeasurement
    case calculatedPosition
    case predictedTrajectory
    case scientificReconstruction
    case educationalSimulation

    public var label: String {
        switch self {
        case .directObservation: "Direct observation"
        case .catalogueMeasurement: "Catalogue measurement"
        case .calculatedPosition: "Calculated position"
        case .predictedTrajectory: "Predicted trajectory"
        case .scientificReconstruction: "Scientific reconstruction"
        case .educationalSimulation: "Educational simulation"
        }
    }

    public var explanation: String {
        switch self {
        case .directObservation: "Recorded by a telescope, spacecraft or observer."
        case .catalogueMeasurement: "Measured and published in an astronomical catalogue."
        case .calculatedPosition: "Computed on this Mac from an ephemeris or catalogue for a given time."
        case .predictedTrajectory: "Extrapolated from orbital data. Not live telemetry."
        case .scientificReconstruction: "Modelled from real data where no direct image exists."
        case .educationalSimulation: "Illustrates a concept. Not a measurement."
        }
    }
}
