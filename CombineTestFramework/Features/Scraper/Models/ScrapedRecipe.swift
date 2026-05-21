//
//  ScrapedRecipe.swift
//  CookingTechResearch
//

import Foundation

/// Raw data model decoded from Cookpad's JSON-LD (schema.org/Recipe)
struct ScrapedRecipe: Codable {
    let name: String?
    let recipeYield: String?
    let recipeIngredient: [String]?
    let recipeInstructions: [ScrapedInstruction]?
    let image: ImageValue?
    let description: String?
    let prepTime: String?
    let cookTime: String?
    let totalTime: String?
    let recipeCategory: String?
    let recipeCuisine: String?
    let keywords: String?
    let datePublished: String?
    let author: AuthorValue?
    let aggregateRating: RatingValue?

    /// JSON-LD `recipeInstructions` can be either a HowToStep object or a plain string.
    struct ScrapedInstruction: Codable {
        let text: String
        let name: String?
        let image: ImageValue?

        init(from decoder: Decoder) throws {
            if let container = try? decoder.container(keyedBy: CodingKeys.self),
               let text = try? container.decode(String.self, forKey: .text) {
                self.text = text
                self.name = try? container.decodeIfPresent(String.self, forKey: .name)
                self.image = try? container.decodeIfPresent(ImageValue.self, forKey: .image)
                return
            }
            // Fallback for plain string array
            let container = try decoder.singleValueContainer()
            self.text = try container.decode(String.self)
            self.name = nil
            self.image = nil
        }

        private enum CodingKeys: String, CodingKey {
            case text, name, image
        }
    }

    /// JSON-LD `image` can be a string URL, an object, or an array of those
    enum ImageValue: Codable {
        case string(String)
        case object(ImageObject)
        case array([ImageValue])

        struct ImageObject: Codable {
            let url: String?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            
            if let str = try? container.decode(String.self) {
                self = .string(str)
                return
            }
            if let obj = try? container.decode(ImageObject.self) {
                self = .object(obj)
                return
            }
            if let arr = try? container.decode([ImageValue].self) {
                self = .array(arr)
                return
            }
            throw DecodingError.typeMismatch(ImageValue.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected string, object, or array for image"))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let str):
                try container.encode(str)
            case .object(let obj):
                try container.encode(obj)
            case .array(let arr):
                try container.encode(arr)
            }
        }

        var url: String? {
            switch self {
            case .string(let str): return str
            case .object(let obj): return obj.url
            case .array(let arr): return arr.first?.url
            }
        }
    }

    /// JSON-LD `author` can be an array, object, or string.
    enum AuthorValue: Codable {
        case string(String)
        case object(AuthorObject)
        case array([AuthorObject])

        struct AuthorObject: Codable {
            let name: String?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let str = try? container.decode(String.self) {
                self = .string(str)
                return
            }
            if let arr = try? container.decode([AuthorObject].self) {
                self = .array(arr)
                return
            }
            if let obj = try? container.decode(AuthorObject.self) {
                self = .object(obj)
                return
            }
            throw DecodingError.typeMismatch(AuthorValue.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected string, object, or array for author"))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let str): try container.encode(str)
            case .object(let obj): try container.encode(obj)
            case .array(let arr): try container.encode(arr)
            }
        }

        var name: String? {
            switch self {
            case .string(let str): return str
            case .object(let obj): return obj.name
            case .array(let arr): return arr.first?.name
            }
        }
    }

    /// JSON-LD `aggregateRating`
    struct RatingValue: Codable {
        let ratingValue: String?
        let ratingCount: String?
        let reviewCount: String?

        // Sometimes they come as Doubles or Ints
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            
            if let val = try? container.decode(String.self, forKey: .ratingValue) {
                ratingValue = val
            } else if let val = try? container.decode(Double.self, forKey: .ratingValue) {
                ratingValue = String(val)
            } else {
                ratingValue = nil
            }
            
            if let count = try? container.decode(String.self, forKey: .ratingCount) {
                ratingCount = count
            } else if let count = try? container.decode(Int.self, forKey: .ratingCount) {
                ratingCount = String(count)
            } else {
                ratingCount = nil
            }
            
            if let review = try? container.decode(String.self, forKey: .reviewCount) {
                reviewCount = review
            } else if let review = try? container.decode(Int.self, forKey: .reviewCount) {
                reviewCount = String(review)
            } else {
                reviewCount = nil
            }
        }
        
        enum CodingKeys: String, CodingKey {
            case ratingValue, ratingCount, reviewCount
        }
    }
}
