import SwiftUI
import NaturalLanguage
import Translation

@available(iOS 18.0, *)
enum PipelineMode: String, CaseIterable {
    case fullPipeline = "1. Full: Trans(EN)->Tok->Found->Trans(ID)"
    case translateTokenize = "2. Trans(EN)->Tok"
    case tokenizeOnly = "3. Tok Only (ID)"
    case foundTokID = "4. Tok->Found (ID)"
    case foundNoTokID = "5. Found Only (ID) No Tok"
    case foundTransNoTok = "6. Trans(EN)->Found->Trans(ID) No Tok"
}

@available(iOS 18.0, *)
struct TranslationModelTestView: View {
    @State private var originalText = "Potong ayam menjadi bagian kecil. Panaskan minyak di wajan dan tumis bawang putih sampai harum. Masukkan ayam, masak sampai matang, lalu angkat."
    @State private var selectedMode: PipelineMode = .fullPipeline
    @State private var useAutoCapitalization = true
    
    // States for each step in the pipeline
    @State private var englishTranslation = ""
    @State private var sentenceChunks: [String] = []
    @State private var foundationModelChunks: [String] = []
    @State private var finalIndonesianChunks: [String] = []
    
    @State private var isProcessing = false
    @State private var progressText = ""
    
    // Translation configurations
    @State private var idToEnConfig: TranslationSession.Configuration?
    @State private var enToIdConfig: TranslationSession.Configuration?
    
    // Temporary variables to hold data during async operations
    @State private var tempEnglishTranslation = ""
    @State private var tempFoundationModelChunks: [String] = []
    
    // Force refresh ID for translation tasks
    @State private var pipelineRunID = UUID()
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                
                Picker("Mode", selection: $selectedMode) {
                    ForEach(PipelineMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.menu) // Menggunakan menu karena modenya banyak
                .padding(.bottom, 5)
                
                Toggle("Auto-Capitalize after periods", isOn: $useAutoCapitalization)
                    .padding(.bottom, 5)
                
                // 1. Original Text
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Original Text (Indonesian)").font(.headline)
                    TextEditor(text: $originalText)
                        .frame(minHeight: 100)
                        .padding(8)
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                        )
                }
                
                Button(action: {
                    startPipeline()
                }) {
                    HStack {
                        if isProcessing {
                            ProgressView().tint(.white)
                        }
                        Text(isProcessing ? progressText : "Start Pipeline Processing")
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(isProcessing)
                
                // 2. Translated to English
                if !englishTranslation.isEmpty {
                    SectionView(title: "2. Translated to English", content: englishTranslation)
                }
                
                // 3. Sentence Chunking (NLTokenizer)
                if !sentenceChunks.isEmpty {
                    VStack(alignment: .leading) {
                        Text("3. Chunked by Sentence (NLTokenizer)").font(.headline)
                        ForEach(0..<sentenceChunks.count, id: \.self) { index in
                            Text("- \(sentenceChunks[index])")
                                .padding(.leading, 10)
                                .font(.body)
                        }
                    }
                }
                
                // 4. Foundation Model Breakdown
                if !foundationModelChunks.isEmpty {
                    VStack(alignment: .leading) {
                        Text("4. Foundation Model (Activity Breakdown)").font(.headline)
                        Text("Simulasi memecah instruksi kompleks menjadi aktivitas individual.").font(.caption).foregroundColor(.gray)
                        ForEach(0..<foundationModelChunks.count, id: \.self) { index in
                            Text("- \(foundationModelChunks[index])")
                                .padding(.leading, 10)
                                .font(.body)
                        }
                    }
                }
                
                // 5. Final Results
                if !finalIndonesianChunks.isEmpty {
                    VStack(alignment: .leading) {
                        Text("5. Final Translation Results").font(.headline)
                        ForEach(0..<finalIndonesianChunks.count, id: \.self) { index in
                            Text("✅ \(finalIndonesianChunks[index])")
                                .padding(.leading, 10)
                                .font(.body)
                                .foregroundColor(.green)
                        }
                    }
                }
                
                // Hidden view to host translation tasks and force refresh on re-runs
                Color.clear
                    .frame(width: 0, height: 0)
                    .id(pipelineRunID)
                    .translationTask(idToEnConfig) { session in
                        do {
                            progressText = "Translating ID -> EN..."
                            let textToTranslate = useAutoCapitalization ? preprocessText(originalText) : originalText
                            let response = try await session.translate(textToTranslate)
                            
                            await MainActor.run {
                                self.englishTranslation = response.targetText
                                self.tempEnglishTranslation = response.targetText
                                
                                if selectedMode == .fullPipeline {
                                    self.processFoundationModel(input: response.targetText, isEnglish: true, useTokenizer: true)
                                } else if selectedMode == .translateTokenize {
                                    self.processTokenizeOnly(isEnglish: true)
                                } else if selectedMode == .foundTransNoTok {
                                    self.processFoundationModel(input: response.targetText, isEnglish: true, useTokenizer: false)
                                }
                            }
                        } catch {
                            print("Translation ID to EN Error: \(error)")
                            await MainActor.run { isProcessing = false }
                        }
                    }
                    .translationTask(enToIdConfig) { session in
                        do {
                            progressText = "Translating EN -> ID..."
                            
                            var translatedFinal: [String] = []
                            for chunk in tempFoundationModelChunks {
                                // Context Injection
                                let response = try await session.translate("Cooking step: \(chunk)")
                                var finalID = response.targetText
                                finalID = finalID.replacingOccurrences(of: "Langkah memasak: ", with: "", options: .caseInsensitive)
                                finalID = finalID.replacingOccurrences(of: "Instruksi memasak: ", with: "", options: .caseInsensitive)
                                finalID = finalID.replacingOccurrences(of: "Langkah memasak:", with: "", options: .caseInsensitive)
                                finalID = finalID.replacingOccurrences(of: "Instruksi memasak:", with: "", options: .caseInsensitive)
                                
                                translatedFinal.append(finalID.trimmingCharacters(in: .whitespacesAndNewlines).capitalized)
                            }
                            
                            await MainActor.run {
                                self.finalIndonesianChunks = translatedFinal
                                self.isProcessing = false
                                self.progressText = "Completed"
                            }
                        } catch {
                            print("Translation EN to ID Error: \(error)")
                            await MainActor.run { isProcessing = false }
                        }
                    }
            }
            .padding()
        }
        .navigationTitle("Pipeline Test")

    }
    
    private func startPipeline() {
        englishTranslation = ""
        sentenceChunks = []
        foundationModelChunks = []
        finalIndonesianChunks = []
        
        isProcessing = true
        progressText = "Starting..."
        
        // Force the translation view to recreate so it picks up the new config 100% of the time
        pipelineRunID = UUID()
        
        idToEnConfig = nil
        enToIdConfig = nil
        
        let localInput = useAutoCapitalization ? preprocessText(originalText) : originalText
        
        if selectedMode == .fullPipeline || selectedMode == .translateTokenize || selectedMode == .foundTransNoTok {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.idToEnConfig = TranslationSession.Configuration(
                    source: Locale.Language(identifier: "id-ID"),
                    target: Locale.Language(identifier: "en-US")
                )
            }
        } else if selectedMode == .tokenizeOnly {
            processTokenizeOnly(isEnglish: false, input: localInput)
        } else if selectedMode == .foundTokID {
            processFoundationModel(input: localInput, isEnglish: false, useTokenizer: true)
        } else if selectedMode == .foundNoTokID {
            processFoundationModel(input: localInput, isEnglish: false, useTokenizer: false)
        }
    }
    
    private func processTokenizeOnly(isEnglish: Bool, input: String = "", endPipeline: Bool = true) {
        progressText = isEnglish ? "Chunking sentences (EN)..." : "Chunking sentences (ID)..."
        
        let textToTokenize = isEnglish ? tempEnglishTranslation : input
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = textToTokenize
        
        var extractedSentences: [String] = []
        tokenizer.enumerateTokens(in: textToTokenize.startIndex..<textToTokenize.endIndex) { tokenRange, _ in
            let sentence = String(textToTokenize[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            extractedSentences.append(sentence)
            return true
        }
        
        self.sentenceChunks = extractedSentences
        if endPipeline {
            self.isProcessing = false
            self.progressText = "Completed"
        }
    }
    
    private func processFoundationModel(input: String, isEnglish: Bool, useTokenizer: Bool) {
        var extractedSentences: [String] = []
        
        if useTokenizer {
            progressText = isEnglish ? "Chunking sentences (EN)..." : "Chunking sentences (ID)..."
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = input
            tokenizer.enumerateTokens(in: input.startIndex..<input.endIndex) { tokenRange, _ in
                let sentence = String(input[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                extractedSentences.append(sentence)
                return true
            }
            self.sentenceChunks = extractedSentences
        } else {
            extractedSentences = [input]
            self.sentenceChunks = [] // Hide the tokenizer UI section
        }
        
        progressText = isEnglish ? "Foundation Model Processing (EN)..." : "Foundation Model Processing (ID)..."
        var extractedActivities: [String] = []
        
        for sentence in extractedSentences {
            let lowercased = sentence.lowercased()
            let andWord = isEnglish ? " and " : " dan "
            let thenWord = isEnglish ? " then " : " lalu "
            let thenWord2 = isEnglish ? " then " : " kemudian "
            
            if lowercased.contains(andWord) || lowercased.contains(thenWord) || (!isEnglish && lowercased.contains(thenWord2)) {
                let parts = sentence
                    .components(separatedBy: andWord)
                    .flatMap { $0.components(separatedBy: thenWord) }
                    .flatMap { isEnglish ? [$0] : $0.components(separatedBy: thenWord2) }
                    .flatMap { $0.components(separatedBy: andWord.capitalized) }
                    .flatMap { $0.components(separatedBy: thenWord.capitalized) }
                    .flatMap { isEnglish ? [$0] : $0.components(separatedBy: thenWord2.capitalized) }
                
                for part in parts {
                    let cleanedPart = part.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
                    if !cleanedPart.isEmpty {
                        extractedActivities.append(cleanedPart.prefix(1).capitalized + cleanedPart.dropFirst())
                    }
                }
            } else {
                extractedActivities.append(sentence)
            }
        }
        
        self.foundationModelChunks = extractedActivities
        self.tempFoundationModelChunks = extractedActivities
        
        if isEnglish {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.enToIdConfig = TranslationSession.Configuration(
                    source: Locale.Language(identifier: "en-US"),
                    target: Locale.Language(identifier: "id-ID")
                )
            }
        } else {
            self.isProcessing = false
            self.progressText = "Completed"
        }
    }
    
    private func preprocessText(_ text: String) -> String {
        var cleanedText = text
        
        // Handle Indonesian informal plurals like "daun²an" or "sayur2" -> "daun-daunan" / "sayur-sayur"
        // Only applies to words with 3 or more letters to prevent breaking things like "O2" or "B12"
        if let regex = try? NSRegularExpression(pattern: "([a-zA-Z]{3,})[²2]", options: .caseInsensitive) {
            let range = NSRange(cleanedText.startIndex..., in: cleanedText)
            cleanedText = regex.stringByReplacingMatches(in: cleanedText, options: [], range: range, withTemplate: "$1-$1")
        }
        
        var result = ""
        var capitalizeNext = true
        
        for char in cleanedText {
            if char.isWhitespace && capitalizeNext {
                result.append(char)
                continue
            }
            if capitalizeNext {
                result.append(char.uppercased())
                capitalizeNext = false
            } else {
                result.append(char)
            }
            if char == "." || char == "!" || char == "?" {
                capitalizeNext = true
            }
        }
        return result
    }
}

struct SectionView: View {
    let title: String
    let content: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Text(content)
                .font(.body)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(8)
        }
    }
}

#Preview {
    if #available(iOS 18.0, *) {
        NavigationStack {
            TranslationModelTestView()
        }
    } else {
        Text("Requires iOS 18")
    }
}
