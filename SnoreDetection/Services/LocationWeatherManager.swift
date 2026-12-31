import CoreLocation
import Foundation
import WeatherKit

struct SessionEnvironmentSnapshot: Codable, Sendable {
    enum Phase: String, Codable, Sendable {
        case start
        case end
    }

    let phase: Phase
    let capturedAt: Date
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double
    let verticalAccuracyMeters: Double?
    let temperatureCelsius: Double?
    let apparentTemperatureCelsius: Double?
    let humidity: Double?
    let pressureMillibars: Double?
    let windSpeedKilometersPerHour: Double?
    let condition: String?
    let forecastSummary: String?
}

@MainActor
final class LocationWeatherManager: NSObject, CLLocationManagerDelegate {
    static let shared = LocationWeatherManager()

    private let locationManager = CLLocationManager()
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func captureSnapshot(phase: SessionEnvironmentSnapshot.Phase) async -> SessionEnvironmentSnapshot? {
        guard let location = await requestCurrentLocation() else {
            print("Ubicació no disponible per al snapshot ambiental")
            return nil
        }

        guard #available(iOS 16.0, *) else {
            print("WeatherKit no està disponible en aquesta versió d'iOS")
            return nil
        }

        do {
            let weather = try await WeatherService.shared.weather(for: location)
            let current = weather.currentWeather
            let forecast = weather.dailyForecast.prefix(3).map { day in
                let high = String(format: "%.1f", day.highTemperature.value)
                let low = String(format: "%.1f", day.lowTemperature.value)
                return "\(day.date.formatted(date: .numeric, time: .omitted)): \(high)/\(low) °C, \(String(describing: day.condition))"
            }.joined(separator: " · ")

            let snapshot = SessionEnvironmentSnapshot(
                phase: phase,
                capturedAt: Date(),
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                altitudeMeters: location.altitude,
                verticalAccuracyMeters: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil,
                temperatureCelsius: current.temperature.value,
                apparentTemperatureCelsius: current.apparentTemperature.value,
                humidity: current.humidity,
                pressureMillibars: current.pressure.value,
                windSpeedKilometersPerHour: current.wind.speed.converted(to: .kilometersPerHour).value,
                condition: String(describing: current.condition),
                forecastSummary: forecast.isEmpty ? nil : forecast
            )

            let temperature = snapshot.temperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "n/d"
            let apparentTemperature = snapshot.apparentTemperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "n/d"
            let humidity = snapshot.humidity.map { String(format: "%.1f%%", $0 * 100) } ?? "n/d"
            let pressure = snapshot.pressureMillibars.map { String(format: "%.1f hPa", $0) } ?? "n/d"
            let wind = snapshot.windSpeedKilometersPerHour.map { String(format: "%.1f km/h", $0) } ?? "n/d"

            print("WeatherKit \(phase.rawValue) rebut")
            let altitude = String(format: "%.1f m", snapshot.altitudeMeters)
            let verticalAccuracy = snapshot.verticalAccuracyMeters.map { String(format: "%.1f m", $0) } ?? "n/d"

            print("  Ubicació: \(snapshot.latitude), \(snapshot.longitude)")
            print("  Alçada: \(altitude) (precisió vertical: \(verticalAccuracy))")
            print("  Temperatura: \(temperature)")
            print("  Sensació tèrmica: \(apparentTemperature)")
            print("  Humitat: \(humidity)")
            print("  Pressió: \(pressure)")
            print("  Vent: \(wind)")
            print("  Condició: \(snapshot.condition ?? "n/d")")
            print("  Previsió: \(snapshot.forecastSummary ?? "n/d")")
            print("Snapshot ambiental \(phase.rawValue) guardat")
            return snapshot
        } catch {
            print("No s'ha pogut obtenir WeatherKit: \(error.localizedDescription)")
            return nil
        }
    }

    func requestWhenInUsePermission() async -> Bool {
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                locationContinuation = nil
                permissionContinuation = continuation
                locationManager.requestWhenInUseAuthorization()
            }
        @unknown default:
            return false
        }
    }

    private var permissionContinuation: CheckedContinuation<Bool, Never>?

    private func requestCurrentLocation() async -> CLLocation? {
        let status = locationManager.authorizationStatus

        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            return await requestLocationUpdate()
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                locationContinuation = continuation
                locationManager.requestWhenInUseAuthorization()
            }
        case .denied, .restricted:
            print("Permís de localització denegat o restringit")
            return nil
        @unknown default:
            return nil
        }
    }

    private func requestLocationUpdate() async -> CLLocation? {
        await withCheckedContinuation { continuation in
            locationContinuation = continuation
            locationManager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if let permissionContinuation {
                self.permissionContinuation = nil
                permissionContinuation.resume(returning: true)
                return
            }

            locationManager.requestLocation()
        case .denied, .restricted:
            if let permissionContinuation {
                self.permissionContinuation = nil
                permissionContinuation.resume(returning: false)
            }

            if let locationContinuation {
                self.locationContinuation = nil
                locationContinuation.resume(returning: nil)
            }
        case .notDetermined:
            break
        @unknown default:
            permissionContinuation?.resume(returning: false)
            permissionContinuation = nil
            locationContinuation?.resume(returning: nil)
            locationContinuation = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let continuation = locationContinuation else { return }
        locationContinuation = nil
        continuation.resume(returning: locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let continuation = locationContinuation else { return }
        locationContinuation = nil
        print("Error obtenint la ubicació: \(error.localizedDescription)")
        continuation.resume(returning: nil)
    }
}

enum SessionEnvironmentStore {
    private static let keyPrefix = "session-environment-"

    static func save(_ snapshot: SessionEnvironmentSnapshot, for sessionID: UUID) {
        do {
            let data = try JSONEncoder().encode(snapshot)
            UserDefaults.standard.set(data, forKey: keyPrefix + sessionID.uuidString + "-" + snapshot.phase.rawValue)
        } catch {
            print("No s'ha pogut guardar el snapshot ambiental: \(error.localizedDescription)")
        }
    }

    static func load(
        sessionID: UUID,
        phase: SessionEnvironmentSnapshot.Phase
    ) -> SessionEnvironmentSnapshot? {
        guard let data = UserDefaults.standard.data(
            forKey: keyPrefix + sessionID.uuidString + "-" + phase.rawValue
        ) else {
            return nil
        }

        return try? JSONDecoder().decode(SessionEnvironmentSnapshot.self, from: data)
    }
}
