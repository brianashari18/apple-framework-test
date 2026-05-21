//
//  ContentView.swift
//  CombineTestFramework
//
//  Created by Brian Anashari
//

import SwiftUI


struct ContentView: View {
    var body: some View {
        TabView {
            VoiceCookingView()
                .tabItem {
                    Label("Voice Cooking", systemImage: "mic")
                }
            
            NavigationStack {
                List {
                    Section(header: Text("Experiments")) {
                        NavigationLink(destination: ScraperExperimentView()) {
                            Label("Cookpad Importer", systemImage: "globe")
                        }
                    }
                }
                .navigationTitle("Research Lab")
            }
            .tabItem {
                Label("Scraper", systemImage: "doc.text.magnifyingglass")
            }
            
            if #available(iOS 18.0, *) {
                NavigationStack {
                    TranslationModelTestView()
                }
                .tabItem {
                    Label("Pipeline Test", systemImage: "text.bubble")
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
