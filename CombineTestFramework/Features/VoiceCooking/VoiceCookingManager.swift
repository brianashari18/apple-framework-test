import SwiftUI
import Speech
import AVFoundation
import Combine

// MARK: - Data Model

struct RecipeIngredient {
    let name: String        // "bawang putih"
    let quantity: String    // "3"
    let unit: String        // "siung"
    let group: String?      // "bumbu halus", "pelengkap", nil
    
    var fullDescription: String {
        if unit.isEmpty {
            return "\(quantity) \(name)"
        }
        return "\(quantity) \(unit) \(name)"
    }
}

struct RecipeStep {
    let instruction: String
    let relatedIngredients: [RecipeIngredient]
}

// MARK: - Manager

class VoiceCookingManager: NSObject, ObservableObject, SFSpeechRecognizerDelegate, AVSpeechSynthesizerDelegate {

    // MARK: - Published State
    @Published var currentStepIndex: Int = 0
    @Published var isListening: Bool = false
    @Published var transcribedText: String = ""
    @Published var lastAnswer: String = ""

    // MARK: - Recipe Data
    var recipeSteps: [RecipeStep] = [
        RecipeStep(
            instruction: "Siapkan wajan dan panaskan dua sendok makan minyak goreng.",
            relatedIngredients: [
                RecipeIngredient(name: "minyak goreng", quantity: "2", unit: "sdm", group: nil)
            ]
        ),
        RecipeStep(
            instruction: "Masukkan bawang merah dan bawang putih, tumis hingga harum.",
            relatedIngredients: [
                RecipeIngredient(name: "bawang merah", quantity: "4", unit: "siung", group: nil),
                RecipeIngredient(name: "bawang putih", quantity: "3", unit: "siung", group: nil)
            ]
        ),
        RecipeStep(
            instruction: "Masukkan telur, lalu orak-arik hingga setengah matang.",
            relatedIngredients: [
                RecipeIngredient(name: "telur", quantity: "2", unit: "butir", group: nil)
            ]
        ),
        RecipeStep(
            instruction: "Masukkan nasi dan bumbu, aduk rata lalu sajikan.",
            relatedIngredients: [
                RecipeIngredient(name: "nasi putih",    quantity: "2",   unit: "porsi",  group: nil),
                RecipeIngredient(name: "kecap manis",   quantity: "1",   unit: "sdm",    group: "bumbu"),
                RecipeIngredient(name: "garam",         quantity: "secukupnya", unit: "", group: "bumbu"),
                RecipeIngredient(name: "merica",        quantity: "secukupnya", unit: "", group: "bumbu"),
                RecipeIngredient(name: "kaldu bubuk",   quantity: "1/2", unit: "sdt",    group: "bumbu")
            ]
        )
    ]

    var currentStep: RecipeStep { recipeSteps[currentStepIndex] }

    // MARK: - Speech & Audio
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "id-ID"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    // Debounce: prevent multiple commands in same utterance
    private var lastCommandTime: Date = .distantPast
    private let commandCooldown: TimeInterval = 2.0

    override init() {
        super.init()
        speechRecognizer?.delegate = self
        speechSynthesizer.delegate = self
        requestPermissions()
        setupAudioSession()
    }

    // MARK: - Setup
    private func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { authStatus in
            print("Speech Auth Status: \(authStatus.rawValue)")
        }
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("Gagal setup audio session: \(error)")
        }
    }

    // MARK: - Cooking Flow
    func startCooking() {
        currentStepIndex = 0
        speakCurrentStep()
    }

    func speakCurrentStep() {
        stopListening()
        let text = currentStep.instruction
        speak(text)
    }

    func speak(_ text: String) {
        speechSynthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "id-ID")
        utterance.rate = 0.48
        speechSynthesizer.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if currentStepIndex < recipeSteps.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.startListening()
            }
        }
    }

    // MARK: - STT: Listening
    func startListening() {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else { return }

        if recognitionTask != nil {
            recognitionTask?.cancel()
            recognitionTask = nil
        }

        do {
            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            guard let request = recognitionRequest else { return }
            request.shouldReportPartialResults = true

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else {
                print("⚠️ Format audio tidak valid (Simulator)")
                return
            }

            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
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
                    DispatchQueue.main.async { self.transcribedText = text }
                    self.handleVoiceCommand(text: text)
                }
                if error != nil { self.stopListening() }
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

    // MARK: - Voice Command Handler (Keyword Spotting)
    private func handleVoiceCommand(text: String) {
        // Debounce: ignore rapid repeat commands
        let now = Date()
        guard now.timeIntervalSince(lastCommandTime) > commandCooldown else { return }

        // 1. Navigation commands
        if text.contains("kembali") || text.contains("sebelumnya") {
            lastCommandTime = now
            previousStep()
        } else if text.contains("loncat ke langkah") || text.contains("langkah ke") {
            lastCommandTime = now
            handleJumpCommand(text: text)
        } else if text.contains("next") || text.contains("lanjut") {
            lastCommandTime = now
            nextStep()
        } else if text.contains("ulang") || text.contains("repeat") {
            lastCommandTime = now
            repeatStep()

        // 2. Ingredient quantity query: "berapa" + nama bahan
        } else if text.contains("berapa") {
            lastCommandTime = now
            handleQuantityQuery(text: text)

        // 3. Ingredient group query: "bumbu halusnya apa", "bahannya apa aja"
        } else if text.contains("apa aja") || text.contains("apa saja") || text.contains("bahan") || text.contains("bumbu") {
            lastCommandTime = now
            handleIngredientListQuery(text: text)
        }
    }

    // MARK: - Ingredient Query: "berapa banyak nasinya?"
    private func handleQuantityQuery(text: String) {
        let ingredients = currentStep.relatedIngredients
        
        // Try to find which ingredient the user is asking about
        for ingredient in ingredients {
            // Check if any part of the ingredient name is mentioned
            let nameParts = ingredient.name.split(separator: " ").map { String($0) }
            let mentioned = nameParts.contains { text.contains($0) }
            
            if mentioned {
                let answer = "\(ingredient.name.capitalized) yang dibutuhkan adalah \(ingredient.fullDescription)."
                DispatchQueue.main.async { self.lastAnswer = answer }
                stopListening()
                speak(answer)
                return
            }
        }
        
        // Fallback: list all ingredients for this step
        if !ingredients.isEmpty {
            let allNames = ingredients.map { $0.fullDescription }.joined(separator: ", ")
            let answer = "Bahan-bahan untuk langkah ini adalah: \(allNames)."
            DispatchQueue.main.async { self.lastAnswer = answer }
            stopListening()
            speak(answer)
        } else {
            let answer = "Tidak ada bahan khusus untuk langkah ini."
            DispatchQueue.main.async { self.lastAnswer = answer }
            stopListening()
            speak(answer)
        }
    }

    // MARK: - Ingredient List Query: "bumbu halusnya apa aja?"
    private func handleIngredientListQuery(text: String) {
        let ingredients = currentStep.relatedIngredients

        // Check if asking for a specific group
        let groupKeywords: [String: String] = [
            "bumbu halus": "bumbu halus",
            "bumbu": "bumbu",
            "pelengkap": "pelengkap"
        ]

        for (keyword, groupName) in groupKeywords {
            if text.contains(keyword) {
                let filtered = ingredients.filter { $0.group?.lowercased() == groupName.lowercased() }
                if !filtered.isEmpty {
                    let list = filtered.map { $0.fullDescription }.joined(separator: ", ")
                    let answer = "\(groupName.capitalized) yang dibutuhkan: \(list)."
                    DispatchQueue.main.async { self.lastAnswer = answer }
                    stopListening()
                    speak(answer)
                    return
                }
            }
        }

        // Fallback: list all ingredients for this step
        if !ingredients.isEmpty {
            let list = ingredients.map { $0.fullDescription }.joined(separator: ", ")
            let answer = "Bahan untuk langkah ini: \(list)."
            DispatchQueue.main.async { self.lastAnswer = answer }
            stopListening()
            speak(answer)
        } else {
            let answer = "Tidak ada bahan khusus untuk langkah ini."
            DispatchQueue.main.async { self.lastAnswer = answer }
            stopListening()
            speak(answer)
        }
    }

    // MARK: - Navigation
    func nextStep() {
        stopListening()
        if currentStepIndex < recipeSteps.count - 1 {
            DispatchQueue.main.async {
                self.currentStepIndex += 1
                self.transcribedText = ""
                self.lastAnswer = ""
                self.speakCurrentStep()
            }
        } else {
            speak("Selamat, proses memasak telah selesai!")
        }
    }

    func repeatStep() {
        stopListening()
        DispatchQueue.main.async {
            self.transcribedText = ""
            self.speakCurrentStep()
        }
    }

    func previousStep() {
        stopListening()
        if currentStepIndex > 0 {
            DispatchQueue.main.async {
                self.currentStepIndex -= 1
                self.transcribedText = ""
                self.lastAnswer = ""
                self.speakCurrentStep()
            }
        } else {
            repeatStep()
        }
    }

    func handleJumpCommand(text: String) {
        let words = text.split(separator: " ")
        var targetNumber: Int? = nil
        let numberMapping: [String: Int] = [
            "satu": 1, "dua": 2, "tiga": 3, "empat": 4, "lima": 5,
            "enam": 6, "tujuh": 7, "delapan": 8, "sembilan": 9, "sepuluh": 10
        ]
        for word in words {
            let clean = String(word).trimmingCharacters(in: .punctuationCharacters)
            if let num = Int(clean) { targetNumber = num; break }
            else if let num = numberMapping[clean] { targetNumber = num; break }
        }
        if let target = targetNumber {
            let idx = target - 1
            if idx >= 0 && idx < recipeSteps.count {
                stopListening()
                DispatchQueue.main.async {
                    self.currentStepIndex = idx
                    self.transcribedText = ""
                    self.lastAnswer = ""
                    self.speakCurrentStep()
                }
            }
        }
    }
}
