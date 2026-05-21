import SwiftUI

struct VoiceCookingView: View {
    @StateObject private var voiceManager = VoiceCookingManager()

    var body: some View {
        VStack(spacing: 20) {
            Text("Voice Cooking Assistant")
                .font(.title2).bold()

            // Step indicator
            Text("Langkah \(voiceManager.currentStepIndex + 1) dari \(voiceManager.recipeSteps.count)")
                .font(.subheadline)
                .foregroundColor(.gray)

            // Current step instruction
            VStack(alignment: .leading, spacing: 8) {
                Label("Instruksi", systemImage: "list.bullet.clipboard")
                    .font(.headline).foregroundColor(.blue)
                Text(voiceManager.currentStep.instruction)
                    .font(.body)
                    .multilineTextAlignment(.leading)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.blue.opacity(0.08))
            .cornerRadius(12)

            // Ingredients for this step
            if !voiceManager.currentStep.relatedIngredients.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Bahan Langkah Ini", systemImage: "basket")
                        .font(.headline).foregroundColor(.orange)
                    ForEach(voiceManager.currentStep.relatedIngredients, id: \.name) { ing in
                        HStack {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 6))
                                .foregroundColor(.orange)
                            Text(ing.fullDescription)
                                .font(.subheadline)
                            if let group = ing.group {
                                Text("(\(group))")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.08))
                .cornerRadius(12)
            }

            // Voice answer bubble (shown when user asks a question)
            if !voiceManager.lastAnswer.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Jawaban", systemImage: "speaker.wave.2")
                        .font(.headline).foregroundColor(.green)
                    Text(voiceManager.lastAnswer)
                        .font(.subheadline)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.08))
                .cornerRadius(12)
            }

            // Mic status
            HStack {
                Image(systemName: voiceManager.isListening ? "mic.fill" : "mic.slash")
                    .foregroundColor(voiceManager.isListening ? .red : .gray)
                Text(voiceManager.isListening
                     ? "Mendengarkan... (\"lanjut\", \"kembali\", \"berapa X?\", \"bahannya apa?\")"
                     : "Sedang berbicara...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // Transcription display
            if !voiceManager.transcribedText.isEmpty {
                Text("🎙 \"\(voiceManager.transcribedText)\"")
                    .font(.caption)
                    .foregroundColor(.purple)
                    .padding(.horizontal)
            }

            // Start button
            Button(action: { voiceManager.startCooking() }) {
                Label(
                    voiceManager.currentStepIndex == 0 && !voiceManager.isListening
                        ? "Mulai Memasak" : "Ulangi dari Awal",
                    systemImage: "play.fill"
                )
                .bold()
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(14)
            }
            .padding(.horizontal)
        }
        .padding()
    }
}

#Preview {
    VoiceCookingView()
}
