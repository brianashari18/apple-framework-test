//
//  ScraperExperimentView.swift
//  CookingTechResearch
//

import SwiftUI

struct ScraperExperimentView: View {
    @State private var urlString = "https://cookpad.com/id/resep/25781159"
    @State private var scraper = CookpadScraper()
    @State private var selectedTab = 0
    
    var body: some View {
        Form {
            Section(header: Text("Input")) {
                TextField("Cookpad URL", text: $urlString)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                
                Button(action: {
                    Task {
                        await scraper.scrape(urlString: urlString)
                    }
                }) {
                    HStack {
                        if case .loading = scraper.state {
                            ProgressView()
                                .padding(.trailing, 4)
                            Text("Scraping...")
                        } else {
                            Text("Start Scrape")
                        }
                    }
                }
                .disabled(urlString.isEmpty || isScraping)
            }
            
            Section(header: Text("Output Picker")) {
                Picker("View Mode", selection: $selectedTab) {
                    Text("Parsed Data").tag(0)
                    Text("Raw JSON").tag(1)
                    Text("Logs").tag(2)
                }
                .pickerStyle(.segmented)
            }
            
            switch selectedTab {
            case 0:
                parsedDataSection
            case 1:
                rawJSONSection
            case 2:
                logsSection
            default:
                EmptyView()
            }
        }
        .navigationTitle("Cookpad Importer")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    private var isScraping: Bool {
        if case .loading = scraper.state { return true }
        return false
    }
    
    @ViewBuilder
    private var parsedDataSection: some View {
        switch scraper.state {
        case .success(let recipe):
            Section(header: Text("Basic Info")) {
                if let imageUrlString = recipe.image?.url, let url = URL(string: imageUrlString) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            ProgressView()
                                .frame(maxWidth: .infinity, alignment: .center)
                                .frame(height: 200)
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(height: 200)
                                .clipped()
                                .cornerRadius(8)
                        case .failure:
                            Image(systemName: "photo.badge.exclamationmark")
                                .frame(maxWidth: .infinity, alignment: .center)
                                .frame(height: 200)
                                .foregroundColor(.secondary)
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .padding(.vertical, 8)
                }

                LabeledContent("Title", value: recipe.name ?? "Unknown")
                LabeledContent("Author", value: recipe.author?.name ?? "Unknown")
                LabeledContent("Description", value: recipe.description ?? "None")
                LabeledContent("Yield", value: recipe.recipeYield ?? "Unknown")
                LabeledContent("Date Published", value: recipe.datePublished ?? "Unknown")
            }
            
            Section(header: Text("Times")) {
                LabeledContent("Prep Time", value: recipe.prepTime ?? "Unknown")
                LabeledContent("Cook Time", value: recipe.cookTime ?? "Unknown")
                LabeledContent("Total Time", value: recipe.totalTime ?? "Unknown")
            }
            
            Section(header: Text("Taxonomy")) {
                LabeledContent("Category", value: recipe.recipeCategory ?? "Unknown")
                LabeledContent("Cuisine", value: recipe.recipeCuisine ?? "Unknown")
                LabeledContent("Keywords", value: recipe.keywords ?? "None")
            }
            
            if let rating = recipe.aggregateRating {
                Section(header: Text("Rating")) {
                    LabeledContent("Value", value: rating.ratingValue ?? "Unknown")
                    LabeledContent("Rating Count", value: rating.ratingCount ?? "0")
                    LabeledContent("Review Count", value: rating.reviewCount ?? "0")
                }
            }
            
            Section(header: Text("Ingredients (\(recipe.recipeIngredient?.count ?? 0))")) {
                if let ingredients = recipe.recipeIngredient {
                    ForEach(ingredients, id: \.self) { ing in
                        Text(ing)
                    }
                } else {
                    Text("No ingredients found")
                        .foregroundColor(.secondary)
                }
            }
            
            Section(header: Text("Steps (\(recipe.recipeInstructions?.count ?? 0))")) {
                if let instructions = recipe.recipeInstructions {
                    ForEach(Array(instructions.enumerated()), id: \.offset) { index, step in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Step \(index + 1)\(step.name != nil ? " - \(step.name!)" : "")")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            if let imgUrlString = step.image?.url, let url = URL(string: imgUrlString) {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .empty:
                                        ProgressView()
                                            .frame(maxWidth: .infinity, alignment: .center)
                                            .frame(height: 150)
                                    case .success(let image):
                                        image
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(height: 150)
                                            .clipped()
                                            .cornerRadius(6)
                                    case .failure:
                                        EmptyView()
                                    @unknown default:
                                        EmptyView()
                                    }
                                }
                            }
                            
                            Text(step.text)
                                .font(.body)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    Text("No instructions found")
                        .foregroundColor(.secondary)
                }
            }
            
        case .error(let err):
            Section(header: Text("Error")) {
                Text(err)
                    .foregroundColor(.red)
            }
            
        case .idle, .loading:
            Section(header: Text("Status")) {
                Text(isScraping ? "Fetching data from Cookpad..." : "Waiting for input.")
                    .foregroundColor(.secondary)
            }
        }
    }
    
    @ViewBuilder
    private var rawJSONSection: some View {
        Section(header: Text("Raw JSON-LD")) {
            if scraper.rawJSON.isEmpty {
                Text("No JSON to display.")
                    .foregroundColor(.secondary)
            } else {
                TextEditor(text: .constant(scraper.rawJSON))
                    .frame(minHeight: 300)
                    .font(.system(.caption, design: .monospaced))
            }
        }
    }
    
    @ViewBuilder
    private var logsSection: some View {
        Section(header: Text("Execution Logs")) {
            if scraper.logs.isEmpty {
                Text("No logs.")
                    .foregroundColor(.secondary)
            } else {
                ForEach(scraper.logs, id: \.self) { log in
                    Text(log)
                        .font(.system(.caption, design: .monospaced))
                        .padding(.vertical, 2)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ScraperExperimentView()
    }
}
