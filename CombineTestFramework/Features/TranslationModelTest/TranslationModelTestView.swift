import SwiftUI
import NaturalLanguage
import Translation
import FoundationModels

@available(iOS 18.0, *)
enum PipelineMode: String, CaseIterable {
    case fullPipeline = "1. Full: Trans(EN)->Tok->FM->Trans(ID)"
    case translateTokenize = "2. Trans(EN)->Tok"
    case tokenizeOnly = "3. Tok Only (ID)"
    case foundTokID = "4. Tok->FoundationModels (ID)"
    case foundNoTokID = "5. FoundationModels Only (ID) No Tok"
    case foundTransNoTok = "6. Trans(EN)->FoundationModels->Trans(ID) No Tok"
    case taggerTrans = "7. Trans(EN)->Tagger->Trans(ID)"
    case taggerFoundationModels = "8. Trans(EN)->Tagger->FM->Trans(ID)"
}

/// Structured output schema for Apple FoundationModels LLM
@available(iOS 18.1, *)
@Generable
struct RecipeActivityList {
    @Guide(description: "A list of individual cooking activity steps extracted from the recipe instruction. Each step must be a single, actionable cooking command.")
    var steps: [String]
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
    
    // An array of unique IDs. Appending a new UUID creates a new hidden view,
    // guaranteeing .translationTask triggers without crashing the daemon.
    @State private var translationTaskViews: [UUID] = [UUID()]
    
    // Temporary variables to hold data during async operations
    @State private var tempEnglishTranslation = ""
    @State private var tempFoundationModelChunks: [String] = []
    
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
                        if selectedMode == .taggerTrans {
                            Text("4. Activity Breakdown (NLTagger)").font(.headline)
                            Text("Memecah kalimat berdasarkan tanda baca/konjungsi yang diikuti kata kerja.").font(.caption).foregroundColor(.gray)
                        } else {
                            Text("4. FoundationModels (Activity Breakdown)").font(.headline)
                            Text("Memecah instruksi menggunakan pemisah kata kunci (dan/lalu/then).").font(.caption).foregroundColor(.gray)
                        }
                        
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
                
                // Hidden view to host translation tasks safely
                ForEach(translationTaskViews, id: \.self) { taskId in
                    Color.clear
                        .frame(width: 0, height: 0)
                        .translationTask(taskId == translationTaskViews.last ? idToEnConfig : nil) { session in await handleIdToEnSession(session) }
                        .translationTask(taskId == translationTaskViews.last ? enToIdConfig : nil) { session in await handleEnToIdSession(session) }
                }
            }
            .padding()
        }
        .navigationTitle("Pipeline Test")
    }
    
    // Extracted logic to keep code clean and reusable
    private func handleIdToEnSession(_ session: TranslationSession) async {
        print("[DEBUG] handleIdToEnSession triggered")
        await performIdToEnTranslation(session: session, isRetry: false)
    }
    
    private func performIdToEnTranslation(session: TranslationSession, isRetry: Bool) async {
        do {
            await MainActor.run { progressText = isRetry ? "Retrying..." : "Checking language support..." }
            
            // Preflight check: ensure the language pair is available/downloaded
            try await session.prepareTranslation()
            
            await MainActor.run { progressText = "Translating ID -> EN..." }
            let textToTranslate = useAutoCapitalization ? preprocessText(originalText) : originalText
            print("[DEBUG] textToTranslate: \(textToTranslate)")
            
            // Wait up to 10 seconds or throw error if it hangs
            let response = try await withThrowingTaskGroup(of: TranslationSession.Response.self) { group in
                group.addTask { return try await session.translate(textToTranslate) }
                group.addTask {
                    try await Task.sleep(nanoseconds: 10_000_000_000) // 10s timeout
                    throw CancellationError()
                }
                let result = try await group.next()!
                group.cancelAll()
                return result
            }
            print("[DEBUG] Translation success: \(response.targetText)")
            
            await MainActor.run {
                self.englishTranslation = response.targetText
                self.tempEnglishTranslation = response.targetText
                print("[DEBUG] Step 1 Output (ID->EN): \(self.englishTranslation)")
                
                if selectedMode == .fullPipeline {
                    self.processFoundationModel(input: response.targetText, isEnglish: true, useTokenizer: true)
                } else if selectedMode == .translateTokenize {
                    self.processTokenizeOnly(isEnglish: true)
                } else if selectedMode == .foundTransNoTok {
                    self.processFoundationModel(input: response.targetText, isEnglish: true, useTokenizer: false)
                } else if selectedMode == .taggerTrans {
                    self.processWithTagger(input: response.targetText, isEnglish: true)
                } else if selectedMode == .taggerFoundationModels {
                    self.processTaggerThenFoundationModel(input: response.targetText)
                }
            }
        } catch {
            print("[DEBUG] Translation ID to EN Error: \(error)")
            
            // Auto-retry once on XPC cold start / connection crash (daemon not warmed up yet)
            let errStr = "\(error)"
            let isXPCCrash = errStr.contains("4097") || errStr.contains("interrupted") || errStr.contains("connection")
            
            if isXPCCrash && !isRetry {
                print("[DEBUG] XPC cold start detected. Waiting 2s then retrying...")
                await MainActor.run { progressText = "Daemon crash, auto-retrying in 2s..." }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await performIdToEnTranslation(session: session, isRetry: true)
                return
            }
            
            let msg: String
            if errStr.contains("unsupportedSourceLanguage") && !isXPCCrash {
                msg = "❌ Bahasa Indonesia belum terdownload.\nBuka Settings → General → Language & Region → Translation → Download Bahasa Indonesia."
            } else if isXPCCrash {
                msg = "❌ XPC Daemon crash (retry juga gagal). Tutup app lalu coba lagi."
            } else {
                msg = "❌ Translation Error: \(error.localizedDescription)"
            }
            await MainActor.run {
                isProcessing = false
                progressText = msg
            }
        }
    }
    
    private func handleEnToIdSession(_ session: TranslationSession) async {
        print("[DEBUG] handleEnToIdSession triggered")
        do {
            await MainActor.run { progressText = "Translating EN -> ID..." }
            print("[DEBUG] Assembling batch text for translation...")
            // Join all chunks into a single string separated by newlines to avoid calling .translate() rapidly in a loop.
            // Rapid consecutive calls to iOS 18 TranslationSession crash the daemon or hang.
            let combinedInput = tempFoundationModelChunks.map { chunk in
                if selectedMode == .taggerTrans {
                    return chunk // No foundation prompt for Tagger mode
                } else {
                    return "Cooking step: \(chunk)"
                }
            }.joined(separator: "\n")
            print("[DEBUG] Combined input lines: \(tempFoundationModelChunks.count)")
            
            // Wait up to 10 seconds or throw error if it hangs
            let response = try await withThrowingTaskGroup(of: TranslationSession.Response.self) { group in
                group.addTask { return try await session.translate(combinedInput) }
                group.addTask {
                    try await Task.sleep(nanoseconds: 10_000_000_000) // 10s timeout
                    throw CancellationError()
                }
                let result = try await group.next()!
                group.cancelAll()
                return result
            }
            
            print("[DEBUG] Batch Translation success")
            var translatedFinal: [String] = []
            let translatedLines = response.targetText.components(separatedBy: "\n")
            
            for line in translatedLines {
                var finalID = line
                finalID = finalID.replacingOccurrences(of: "Langkah memasak: ", with: "", options: .caseInsensitive)
                finalID = finalID.replacingOccurrences(of: "Instruksi memasak: ", with: "", options: .caseInsensitive)
                finalID = finalID.replacingOccurrences(of: "Langkah memasak:", with: "", options: .caseInsensitive)
                finalID = finalID.replacingOccurrences(of: "Instruksi memasak:", with: "", options: .caseInsensitive)
                
                // Fix Apple's literal translation for culinary "remove"
                if finalID.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == "memindahkan" || 
                   finalID.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == "hapus" {
                    finalID = "Angkat"
                } else {
                    finalID = finalID.replacingOccurrences(of: "Memindahkan", with: "Angkat", options: .caseInsensitive)
                    finalID = finalID.replacingOccurrences(of: "Hapus", with: "Angkat", options: .caseInsensitive)
                }
                
                let cleaned = finalID.trimmingCharacters(in: .whitespacesAndNewlines).capitalized
                if !cleaned.isEmpty {
                    translatedFinal.append(cleaned)
                }
            }
            
            await MainActor.run {
                self.finalIndonesianChunks = translatedFinal
                self.isProcessing = false
                self.progressText = "Completed"
                
                print("[DEBUG] Step 3 Output (EN->ID Final Results):")
                for (i, chunk) in self.finalIndonesianChunks.enumerated() {
                    print("  [\(i+1)] \(chunk)")
                }
            }
        } catch {
            print("[DEBUG] Translation EN to ID Error: \(error)")
            await MainActor.run {
                isProcessing = false
                progressText = "Failed (Retry)"
            }
        }
    }
    
    private func startPipeline() {
        print("[DEBUG] startPipeline() triggered")
        englishTranslation = ""
        sentenceChunks = []
        foundationModelChunks = []
        finalIndonesianChunks = []
        
        isProcessing = true
        progressText = "Starting..."
        
        // Reset configs
        idToEnConfig = nil
        enToIdConfig = nil
        
        // Spawn a brand new translation view modifier by appending a new UUID
        translationTaskViews.append(UUID())
        
        let localInput = useAutoCapitalization ? preprocessText(originalText) : originalText
        print("[DEBUG] localInput length: \(localInput.count)")
        
        if selectedMode == .fullPipeline || selectedMode == .translateTokenize || selectedMode == .foundTransNoTok || selectedMode == .taggerTrans || selectedMode == .taggerFoundationModels {
            print("[DEBUG] Scheduling ID -> EN configuration change...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.idToEnConfig = TranslationSession.Configuration(
                    source: Locale.Language(identifier: "id-ID"),
                    target: Locale.Language(identifier: "en-US")
                )
            }
        } else if selectedMode == .tokenizeOnly {
            print("[DEBUG] Running processTokenizeOnly directly")
            processTokenizeOnly(isEnglish: false, input: localInput)
        } else if selectedMode == .foundTokID {
            print("[DEBUG] Running processFoundationModel (Tok) directly")
            processFoundationModel(input: localInput, isEnglish: false, useTokenizer: true)
        } else if selectedMode == .foundNoTokID {
            print("[DEBUG] Running processFoundationModel (No Tok) directly")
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
        print("[DEBUG] Step 2a Output (NLTokenizer Chunks):")
        for (i, sentence) in extractedSentences.enumerated() {
            print("  [\(i+1)] \(sentence)")
        }
        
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
            self.sentenceChunks = []
        }
        
        progressText = isEnglish ? "FoundationModels Processing (EN)..." : "FoundationModels Processing (ID)..."
        
        if #available(iOS 18.1, *) {
            Task {
                do {
                    guard case .available = SystemLanguageModel.default.availability else {
                        await MainActor.run {
                            self.progressText = "Apple Intelligence tidak tersedia di perangkat ini."
                            self.isProcessing = false
                        }
                        print("[DEBUG] FoundationModels: Apple Intelligence not available")
                        return
                    }
                    
                    let session = LanguageModelSession()
                    let combinedInput = extractedSentences.joined(separator: " ")
                    let langContext = isEnglish ? "English" : "Indonesian"
                    let prompt = """
                    You are a cooking assistant. Break down the following \(langContext) recipe instruction into individual cooking activity steps.
                    
                    Rules:
                    - Each step must be a single, short, actionable cooking command.
                    - Do NOT split ingredient lists (e.g. "ginger, garlic, and galangal" is one item, not three steps).
                    - Only split at actual cooking actions like: stir, add, heat, fry, boil, cover, remove, drain, cut, etc.
                    - IMPORTANT: If a condition or waiting state appears (e.g. "after X is cold", "until X changes color", "once X is done"), convert it into an explicit waiting step: "Wait until [condition]". Do NOT discard it.
                    - Example: "fry the chicken, after the chicken is cold, cut it" → ["Fry the chicken", "Wait until the chicken is cold", "Cut the chicken"]
                    
                    Instruction: \(combinedInput)
                    """
                    
                    print("[DEBUG] FoundationModels: Sending prompt...")
                    let response = try await session.respond(
                        to: prompt,
                        generating: RecipeActivityList.self
                    )
                    
                    let steps = response.content.steps
                    print("[DEBUG] Step 2 Output (FoundationModels Chunks):")
                    for (i, step) in steps.enumerated() {
                        print("  [\(i+1)] \(step)")
                    }
                    
                    await MainActor.run {
                        self.foundationModelChunks = steps
                        self.tempFoundationModelChunks = steps
                        
                        if isEnglish {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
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
                } catch {
                    print("[DEBUG] FoundationModels Error: \(error)")
                    await MainActor.run {
                        self.progressText = "FoundationModels Error: \(error.localizedDescription)"
                        self.isProcessing = false
                    }
                }
            }
        } else {
            // Fallback for iOS < 18.1
            self.progressText = "FoundationModels membutuhkan iOS 18.1+"
            self.isProcessing = false
            print("[DEBUG] FoundationModels: Requires iOS 18.1+")
        }
    }
    
    private func processWithTagger(input: String, isEnglish: Bool) {
        progressText = isEnglish ? "NLTagger Processing (EN)..." : "NLTagger Processing (ID)..."
        self.sentenceChunks = [] // Hide Tokenizer UI initially
        
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        let options: NLTagger.Options = [.omitWhitespace]
        
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = input
        
        var extractedActivities: [String] = []
        
        tokenizer.enumerateTokens(in: input.startIndex..<input.endIndex) { tokenRange, _ in
            let sentence = String(input[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            tagger.string = sentence
            
            var lastIndex = sentence.startIndex
            let splitTriggers = isEnglish ? ["and", "then", "after", "next", ","] : ["dan", "lalu", "kemudian", "setelah", "terus", ","]
            var potentialSplitPoint: String.Index? = nil
            
            // Dictionary to correct Apple's ML model mistakes (e.g. sauté is often tagged Adjective, flavoring as Verb)
            let knownVerbs = [
                "cook", "season", "preheat", "marinate", "chop", "add", "put", "pour", "shake", "peel",
                "slice", "knead", "drain", "mince", "mix", "combine", "grate", "cut", "split", "dice",
                "whip", "blend", "beat", "whisk", "dust", "stir", "cover", "melt", "grease", "spread",
                "caramelise", "caramelize", "frost", "glaze", "cool", "shape", "roll", "defrost",
                "boil", "bake", "grill", "fry", "deep-fry", "saute", "sauté", "roast", "steam",
                "simmer", "blanch", "broil", "poach", "braise", "stir-fry", "smoke", "stew",
                "remove", "heat", "serve", "continue", "prepare", "place", "set", "let", "uncover", "turn"
            ]
            let falseVerbs = [
                "flavoring", "leaves", "granulated", "spices", "seasoning", "dressing", 
                "minced", "chopped", "sliced", "diced", "peeled", "grated", "mashed", "crushed",
                "lemongrass", "ginger", "galangal", "garlic", "onion", "shallot", "tomato", 
                "chili", "pepper", "chicken", "beef", "pork", "fish", "salt", "sugar", "water", 
                "oil", "sauce", "powder"
            ]
            
            tagger.enumerateTags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass, options: options) { tag, wordRange in
                let word = String(sentence[wordRange])
                let lowerWord = word.lowercased()
                
                if splitTriggers.contains(lowerWord) {
                    if potentialSplitPoint == nil {
                        potentialSplitPoint = wordRange.lowerBound
                    }
                } else {
                    var isVerb = false
                    if let tag = tag, (tag == .verb || tag == .idiom) {
                        isVerb = true
                    }
                    
                    if isEnglish {
                        if knownVerbs.contains(lowerWord) { isVerb = true }
                        if falseVerbs.contains(lowerWord) { isVerb = false }
                    }
                    
                    if isVerb {
                        if let splitIndex = potentialSplitPoint {
                            let chunk = String(sentence[lastIndex..<splitIndex]).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
                            if !chunk.isEmpty {
                                extractedActivities.append(chunk.prefix(1).capitalized + chunk.dropFirst())
                            }
                            lastIndex = wordRange.lowerBound
                            potentialSplitPoint = nil
                        }
                    } else if let tag = tag, (tag == .adverb || tag == .particle) {
                        // Keep potential split point alive for adverbs (e.g. "and carefully fry")
                    } else {
                        // Reset for nouns, adjectives, etc. (e.g. "and cucumbers" -> don't split)
                        potentialSplitPoint = nil
                    }
                }
                return true
            }
            
            let finalChunk = String(sentence[lastIndex..<sentence.endIndex]).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if !finalChunk.isEmpty {
                extractedActivities.append(finalChunk.prefix(1).capitalized + finalChunk.dropFirst())
            }
            return true
        }
        
        self.foundationModelChunks = extractedActivities
        self.tempFoundationModelChunks = extractedActivities
        
        print("[DEBUG] Step 2 Output (NLTagger Activity Chunks):")
        for (i, act) in extractedActivities.enumerated() {
            print("  [\(i+1)] \(act)")
        }
        
        if isEnglish {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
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
    
    /// Segmen 8: NLTagger pre-chunks the EN text, then FoundationModels LLM refines each chunk
    /// and converts any conditional phrases into explicit "Wait until..." steps.
    private func processTaggerThenFoundationModel(input: String) {
        progressText = "NLTagger Pre-chunking..."
        
        // Step 1: Run NLTagger to get initial structural chunks
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        let options: NLTagger.Options = [.omitWhitespace]
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = input
        
        var taggerChunks: [String] = []
        let knownVerbs = [
            "cook", "season", "preheat", "marinate", "chop", "add", "put", "pour", "shake", "peel",
            "slice", "knead", "drain", "mince", "mix", "combine", "grate", "cut", "split", "dice",
            "whip", "blend", "beat", "whisk", "dust", "stir", "cover", "melt", "grease", "spread",
            "caramelise", "caramelize", "frost", "glaze", "cool", "shape", "roll", "defrost",
            "boil", "bake", "grill", "fry", "deep-fry", "saute", "sauté", "roast", "steam",
            "simmer", "blanch", "broil", "poach", "braise", "stir-fry", "smoke", "stew",
            "remove", "heat", "serve", "continue", "prepare", "place", "set", "let", "uncover", "turn"
        ]
        let falseVerbs = [
            "flavoring", "leaves", "granulated", "spices", "seasoning", "dressing",
            "minced", "chopped", "sliced", "diced", "peeled", "grated", "mashed", "crushed",
            "lemongrass", "ginger", "galangal", "garlic", "onion", "shallot", "tomato",
            "chili", "pepper", "chicken", "beef", "pork", "fish", "salt", "sugar", "water",
            "oil", "sauce", "powder"
        ]
        
        tokenizer.enumerateTokens(in: input.startIndex..<input.endIndex) { tokenRange, _ in
            let sentence = String(input[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            tagger.string = sentence
            var lastIndex = sentence.startIndex
            let splitTriggers = ["and", "then", "after", "next", ","]
            var potentialSplitPoint: String.Index? = nil
            
            tagger.enumerateTags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass, options: options) { tag, wordRange in
                let word = String(sentence[wordRange])
                let lowerWord = word.lowercased()
                if splitTriggers.contains(lowerWord) {
                    if potentialSplitPoint == nil { potentialSplitPoint = wordRange.lowerBound }
                } else {
                    var isVerb = false
                    if let tag = tag, (tag == .verb || tag == .idiom) { isVerb = true }
                    if knownVerbs.contains(lowerWord) { isVerb = true }
                    if falseVerbs.contains(lowerWord) { isVerb = false }
                    
                    if isVerb {
                        if let splitIndex = potentialSplitPoint {
                            let chunk = String(sentence[lastIndex..<splitIndex]).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
                            if !chunk.isEmpty { taggerChunks.append(chunk.prefix(1).capitalized + chunk.dropFirst()) }
                            lastIndex = wordRange.lowerBound
                            potentialSplitPoint = nil
                        }
                    } else if let tag = tag, (tag == .adverb || tag == .particle) {
                    } else { potentialSplitPoint = nil }
                }
                return true
            }
            let finalChunk = String(sentence[lastIndex..<sentence.endIndex]).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if !finalChunk.isEmpty { taggerChunks.append(finalChunk.prefix(1).capitalized + finalChunk.dropFirst()) }
            return true
        }
        
        print("[DEBUG] Step 2a Output (Tagger Pre-chunks):")
        for (i, chunk) in taggerChunks.enumerated() { print("  [\(i+1)] \(chunk)") }
        self.sentenceChunks = taggerChunks
        
        // Step 2: Send tagger chunks to FoundationModels for semantic refinement
        progressText = "FoundationModels Refining..."
        
        if #available(iOS 18.1, *) {
            Task {
                do {
                    guard case .available = SystemLanguageModel.default.availability else {
                        await MainActor.run {
                            self.progressText = "Apple Intelligence tidak tersedia di perangkat ini."
                            self.isProcessing = false
                        }
                        return
                    }
                    let session = LanguageModelSession()
                    let combinedInput = taggerChunks.joined(separator: ". ")
                    let prompt = """
                    You are a cooking assistant. The following are cooking activity steps that have been pre-split by a grammar parser.
                    Your job is to refine them:
                    - Merge any steps that are too fragmented and belong together (e.g. "Remove" and "Drain" happening at the same moment).
                    - If a condition or waiting state appears (e.g. "after X is cold", "until X changes color"), convert it into an explicit waiting step: "Wait until [condition]".
                    - Do NOT split ingredient lists.
                    - Return the refined list of complete, actionable cooking steps.
                    
                    Pre-split steps: \(combinedInput)
                    """
                    
                    print("[DEBUG] FoundationModels (Segmen 8): Sending refinement prompt...")
                    let response = try await session.respond(to: prompt, generating: RecipeActivityList.self)
                    let steps = response.content.steps
                    
                    print("[DEBUG] Step 2b Output (FM Refined Chunks):")
                    for (i, step) in steps.enumerated() { print("  [\(i+1)] \(step)") }
                    
                    await MainActor.run {
                        self.foundationModelChunks = steps
                        self.tempFoundationModelChunks = steps
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            self.enToIdConfig = TranslationSession.Configuration(
                                source: Locale.Language(identifier: "en-US"),
                                target: Locale.Language(identifier: "id-ID")
                            )
                        }
                    }
                } catch {
                    print("[DEBUG] FoundationModels Segmen 8 Error: \(error)")
                    await MainActor.run {
                        self.progressText = "FM Error: \(error.localizedDescription)"
                        self.isProcessing = false
                    }
                }
            }
        } else {
            self.progressText = "FoundationModels membutuhkan iOS 18.1+"
            self.isProcessing = false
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
