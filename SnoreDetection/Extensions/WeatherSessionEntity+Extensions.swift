import Foundation

extension WeatherStartSessionEntity {
    func apply(snapshot: SessionEnvironmentSnapshot) {
        capturedAt = snapshot.capturedAt
        latitude = snapshot.latitude
        longitude = snapshot.longitude
        altitudeMeters = snapshot.altitudeMeters
        verticalAccuracyMeters = snapshot.verticalAccuracyMeters ?? 0
        temperatureCelsius = snapshot.temperatureCelsius ?? 0
        apparentTemperatureCelsius = snapshot.apparentTemperatureCelsius ?? 0
        humidity = snapshot.humidity ?? 0
        pressureMillibars = snapshot.pressureMillibars ?? 0
        windSpeedKilometersPerHour = snapshot.windSpeedKilometersPerHour ?? 0
        condition = snapshot.condition
        forecastSummary = snapshot.forecastSummary
    }
}

extension WeatherEndSessionEntity {
    func apply(snapshot: SessionEnvironmentSnapshot) {
        capturedAt = snapshot.capturedAt
        latitude = snapshot.latitude
        longitude = snapshot.longitude
        altitudeMeters = snapshot.altitudeMeters
        verticalAccuracyMeters = snapshot.verticalAccuracyMeters ?? 0
        temperatureCelsius = snapshot.temperatureCelsius ?? 0
        apparentTemperatureCelsius = snapshot.apparentTemperatureCelsius ?? 0
        humidity = snapshot.humidity ?? 0
        pressureMillibars = snapshot.pressureMillibars ?? 0
        windSpeedKilometersPerHour = snapshot.windSpeedKilometersPerHour ?? 0
        condition = snapshot.condition
        forecastSummary = snapshot.forecastSummary
    }
}
