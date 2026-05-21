import SwiftUI
import Speech
import AVFoundation
import Combine

class VoiceCookingManager: NSObject, ObservableObject, SFSpeechRecognizerDelegate, AVSpeechSynthesizerDelegate {
    // MARK: - State
    @Published var recipeSteps: [String] = [
        "Langkah pertama, siapkan wajan dan panaskan minyak.",
        "Langkah kedua, masukkan bawang merah dan bawang putih, tumis hingga harum.",
        "Langkah ketiga, masukkan telur, lalu orak-arik.",
        "Langkah terakhir, masukkan nasi dan bumbu, aduk rata lalu sajikan."
    ]
    @Published var currentStepIndex: Int = 0
    @Published var isListening: Bool = false
    @Published var transcribedText: String = ""
    
    // MARK: - Speech & Audio Properties
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "id-ID")) // Pake bahasa Indonesia
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    override init() {
        super.init()
        speechRecognizer?.delegate = self
        speechSynthesizer.delegate = self
        requestPermissions()
        setupAudioSession()
    }
    
    // 1. Minta Izin Mic & Speech
    private func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { authStatus in
            print("Speech Auth Status: \(authStatus.rawValue)")
        }
    }
    
    // Setup Audio Session 1x di awal untuk menghindari crash Simulator
    private func setupAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            // Pakai playAndRecord biar bisa ngomong dan dengerin gantian tanpa error
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("Gagal setup audio session: \(error)")
        }
    }
    
    // 2. Mulai Proses Memasak
    func startCooking() {
        currentStepIndex = 0
        speakCurrentStep()
    }
    
    // 3. TTS: Membacakan Teks (Speaker)
    func speakCurrentStep() {
        stopListening() // Matiin mic pas lagi ngomong biar ga feedback
        
        let stepText = recipeSteps[currentStepIndex]
        let utterance = AVSpeechUtterance(string: stepText)
        utterance.voice = AVSpeechSynthesisVoice(language: "id-ID") // Suara Indonesia
        utterance.rate = 0.5 // Kecepatan ngomong wajar
        
        speechSynthesizer.speak(utterance)
    }
    
    // Dipanggil otomatis sama iOS pas selesai ngomong (TTS beres)
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // Kalo belum beres semua langkahnya, nyalain mic
        if currentStepIndex < recipeSteps.count {
            // Kasih delay dikit biar audio engine nafas (khususnya buat Simulator)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.startListening()
            }
        }
    }
    
    // 4. STT: Mendengarkan Perintah "Next" / "Lanjut"
    func startListening() {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else { return }
        
        if recognitionTask != nil {
            recognitionTask?.cancel()
            recognitionTask = nil
        }
        
        do {
            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            guard let request = recognitionRequest else { return }
            request.shouldReportPartialResults = true // Biar dapet teks sedini mungkin
            
            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            
            // Bypass Bug Simulator: Pastikan format audio valid (sample rate > 0)
            // Kalau di Simulator kadang ini balikin 0 Hz dan bikin crash
            guard format.sampleRate > 0 else {
                print("⚠️ [Error Simulator] Format audio mic tidak valid (0 Hz). Harap test di Real Device.")
                return
            }
            
            inputNode.removeTap(onBus: 0) // Wajib buat mencegah error "tap already installed"
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                // Cek frameLength wajib untuk Simulator biar ga crash "mDataByteSize (0)"
                if buffer.frameLength > 0 {
                    self.recognitionRequest?.append(buffer)
                }
            }
            
            audioEngine.prepare()
            try audioEngine.start()
            
            DispatchQueue.main.async { self.isListening = true }
            
            recognitionTask = speechRecognizer?.recognitionTask(with: request) { result, error in
                if let result = result {
                    let text = result.bestTranscription.formattedString.lowercased()
                    DispatchQueue.main.async {
                        self.transcribedText = text
                    }
                    
                    // KEYWORD SPOTTING
                    if text.contains("kembali") || text.contains("sebelumnya") {
                        self.previousStep()
                    } else if text.contains("loncat ke langkah") || text.contains("langkah ke") {
                        self.handleJumpCommand(text: text)
                    } else if text.contains("next") || text.contains("lanjut") {
                        self.nextStep()
                    } else if text.contains("ulang") || text.contains("repeat") {
                        self.repeatStep()
                    }
                }
                
                if error != nil {
                    self.stopListening()
                }
            }
        } catch {
            print("Gagal memulai audio engine: \(error)")
        }
    }
    
    func stopListening() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        
        recognitionRequest = nil
        recognitionTask = nil
        DispatchQueue.main.async { self.isListening = false }
    }
    
    // 5. Logic Pindah Step
    func nextStep() {
        stopListening()
        if currentStepIndex < recipeSteps.count - 1 {
            DispatchQueue.main.async {
                self.currentStepIndex += 1
                self.transcribedText = ""
                self.speakCurrentStep()
            }
        } else {
            // Selesai
            let utterance = AVSpeechUtterance(string: "Selamat, proses memasak telah selesai!")
            utterance.voice = AVSpeechSynthesisVoice(language: "id-ID")
            speechSynthesizer.speak(utterance)
        }
    }
    
    func repeatStep() {
        stopListening()
        DispatchQueue.main.async {
            self.transcribedText = ""
            self.speakCurrentStep()
        }
    }
    
    // 6. Logic Mundur / Loncat
    func previousStep() {
        stopListening()
        if currentStepIndex > 0 {
            DispatchQueue.main.async {
                self.currentStepIndex -= 1
                self.transcribedText = ""
                self.speakCurrentStep()
            }
        } else {
            // Kalau udah di langkah pertama, ulangi aja
            repeatStep()
        }
    }
    
    func handleJumpCommand(text: String) {
        // Coba ngekstrak angka dari ucapan (bisa berupa angka "2" atau huruf "dua")
        let words = text.split(separator: " ")
        var targetNumber: Int? = nil
        
        let numberMapping: [String: Int] = [
            "satu": 1, "dua": 2, "tiga": 3, "empat": 4, "lima": 5,
            "enam": 6, "tujuh": 7, "delapan": 8, "sembilan": 9, "sepuluh": 10
        ]
        
        for word in words {
            let cleanWord = String(word).trimmingCharacters(in: .punctuationCharacters)
            if let num = Int(cleanWord) {
                targetNumber = num
                break
            } else if let num = numberMapping[cleanWord] {
                targetNumber = num
                break
            }
        }
        
        if let target = targetNumber {
            let targetIndex = target - 1 // Array mulai dari 0 (Langkah 1 = index 0)
            if targetIndex >= 0 && targetIndex < recipeSteps.count {
                stopListening()
                DispatchQueue.main.async {
                    self.currentStepIndex = targetIndex
                    self.transcribedText = ""
                    self.speakCurrentStep()
                }
            }
        }
    }
}
