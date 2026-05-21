import SwiftUI

struct VoiceCookingView: View {
    @StateObject private var voiceManager = VoiceCookingManager()
     
    var body: some View {
        VStack(spacing: 30) {
            Text("Test Voice")
                .font(.largeTitle)
                .bold()
            
            // Tampilan Langkah Saat Ini
            VStack {
                Text("Langkah \(voiceManager.currentStepIndex + 1)")
                    .font(.headline)
                    .foregroundColor(.gray)
                
                Text(voiceManager.recipeSteps[voiceManager.currentStepIndex])
                    .font(.title2)
                    .multilineTextAlignment(.center)
                    .padding()
            }
            .padding()
            .background(Color.blue.opacity(0.1))
            .cornerRadius(15)
            
            // Status Mendengarkan
            if voiceManager.isListening {
                HStack {
                    Image(systemName: "mic.fill")
                        .foregroundColor(.red)
                    Text("Mendengarkan... (Coba bilang 'Lanjut')")
                }
                .font(.subheadline)
            } else {
                Text("Sedang membaca resep...")
                    .foregroundColor(.gray)
                    .font(.subheadline)
            }
            
            // Tombol Mulai
            Button(action: {
                voiceManager.startCooking()
            }) {
                Text(voiceManager.currentStepIndex == 0 && !voiceManager.isListening ? "Mulai Memasak" : "Ulangi Langkah Ini")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .padding(.horizontal)
            
            // Teks yang ditranskrip (Buat debugging)
            if !voiceManager.transcribedText.isEmpty {
                Text("Kamu bilang: \"\(voiceManager.transcribedText)\"")
                    .italic()
                    .foregroundColor(.gray)
            }
        }
        .padding()
    }
}
