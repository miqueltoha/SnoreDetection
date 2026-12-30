//
//  SleepTrackingView.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 17/3/25.
//

import SwiftUI
import UIKit

struct SleepTrackingView: View {
  @EnvironmentObject var trackingViewModel: TrackingViewModel
  @EnvironmentObject var toastManager: ToastManager
  @StateObject private var viewModel: SleepTrackingViewModel

  @State private var bedtime = Date()
  @State private var wakeTime = Calendar.current.date(byAdding: .hour, value: 8, to: Date())!
  @State private var isShowingPreparation = false
  @State private var isShowingSnoreCloud = false
  @State private var selectedTags: Set<SleepContextTag> = []

  init(sleepDataManager: SleepDataManager, toastManager: ToastManager) {
    _viewModel = StateObject(
      wrappedValue: SleepTrackingViewModel(
        sleepDataManager: sleepDataManager,
        toastManager: toastManager
      )
    )
  }

  var body: some View {
    ZStack(alignment: .bottom) {
      ScrollView {
        VStack(spacing: 24) {
          SleepClockSelector(bedtime: $bedtime, wakeTime: $wakeTime)
          
          Text(viewModel.isTracking ? "🔴 Gravació en curs..." : "🟢 Preparat per iniciar")
            .font(.title)

          HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
              .foregroundStyle(.orange)
            Text("Episodis de ronc")
            Spacer()
            Text("\(viewModel.snoreCount)")
              .font(.title2.bold().monospacedDigit())
              .foregroundStyle(.orange)
          }
          .padding()
          .background(Color.orange.opacity(0.12))
          .clipShape(RoundedRectangle(cornerRadius: 14))
          .accessibilityElement(children: .combine)
          .accessibilityLabel("Episodis de ronc: \(viewModel.snoreCount)")

          // 🔊 Info RMS
          VStack(spacing: 12) {
            Text("🧠 Classificador d'àudio:")
            Text(viewModel.soundAnalysisLabel)
              .font(.headline)
              .foregroundColor(.purple)
            Text("Grup: \(viewModel.soundAnalysisCategory)")
              .font(.subheadline.weight(.medium))
              .foregroundColor(.indigo)
            Text(String(format: "%.1f%% de confiança", viewModel.soundAnalysisConfidence * 100))
              .font(.subheadline)
              .foregroundColor(.secondary)
            Text("Possible pauses respiratòries: \(viewModel.possibleApneaCount)")
              .font(.subheadline.weight(.medium))
              .foregroundColor(.orange)
            if viewModel.possibleApneaCount > 0 {
              Text(String(format: "Última pausa: %.1f segons", viewModel.lastPossibleApneaDuration))
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Text("🔊 Soroll actual (RMS):")
            Text(String(format: "%.5f", viewModel.currentRMS))
              .font(.headline)
              .foregroundColor(.blue)
            
            Text("📈 Mitjana sessió (RMS):")
            Text(String(format: "%.5f", viewModel.averageRMS))
              .font(.headline)
              .foregroundColor(.green)
          }
        }
        .frame(maxWidth: .infinity)
        .padding()
      }

      if isShowingSnoreCloud {
        SnoreCloudBanner(confidence: viewModel.snoreBannerConfidence)
          .id(viewModel.snoreBannerSequence)
          .padding(.bottom, 120)
          .transition(.opacity)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(action: toggleTracking) {
        Text(viewModel.isTracking ? "Atura Seguiment" : "Inicia Seguiment")
          .font(.headline)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .background(viewModel.isTracking ? Color.red : Color.green)
          .foregroundColor(.white)
          .clipShape(Capsule())
      }
      .padding(.horizontal)
      .padding(.vertical, 10)
      .background(.regularMaterial)
    }
    .onReceive(trackingViewModel.$shouldStopTracking) { shouldStop in
      if shouldStop {
        print("🛑 SleepTrackingView rep l'ordre d'aturar el tracking")
        viewModel.stopTracking()
      }
    }
    .onReceive(viewModel.$snoreBannerSequence.dropFirst()) { sequence in
      guard sequence > 0 else { return }

      withAnimation(.easeOut(duration: 0.2)) {
        isShowingSnoreCloud = true
      }

      DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
        guard sequence == viewModel.snoreBannerSequence else { return }
        withAnimation(.easeIn(duration: 0.3)) {
          isShowingSnoreCloud = false
        }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
      viewModel.handleScenePhaseChange()
    }
    .sheet(isPresented: $isShowingPreparation) {
      SessionPreparationView(selectedTags: $selectedTags) {
        viewModel.startTracking(tags: selectedTags)
      }
    }
    .toastView(toastManager: toastManager)
    .alert(
      "No es pot iniciar la sessió",
      isPresented: Binding(
        get: { viewModel.startTrackingError != nil },
        set: { isPresented in
          if !isPresented {
            viewModel.startTrackingError = nil
          }
        }
      )
    ) {
      Button("D'acord", role: .cancel) {
        viewModel.startTrackingError = nil
      }
    } message: {
      Text(viewModel.startTrackingError ?? "")
    }
  }

  private func toggleTracking() {
    if viewModel.isTracking {
      viewModel.stopTracking()
    } else {
      selectedTags.removeAll()
      isShowingPreparation = true
    }
  }
}
