import Foundation

/// Maps raw exercise dataset muscle identifiers into human-friendly labels.
public enum MuscleFormatter {
    private static let mapping: [String: String] = [
        "abductors": "Outer hips",
        "adductors": "Inner thighs",
        "anterior_deltoid": "Front shoulders",
        "erector_spinae": "Lower back",
        "gastrocnemius": "Calves",
        "gluteus_maximus": "Glutes",
        "gluteus_medius": "Side glutes",
        "hamstrings": "Hamstrings",
        "hip_flexors": "Hip flexors",
        "lateral_deltoid": "Side shoulders",
        "obliques": "Obliques",
        "pectoralis_major": "Chest",
        "posterior_deltoid": "Rear shoulders",
        "quadratus_lumborum": "Deep lower back",
        "quadriceps": "Quads",
        "rectus_abdominis": "Abs",
        "serratus_anterior": "Serratus",
        "soleus": "Lower calves",
        "transverse_abdominis": "Deep core",
        "trapezius": "Upper back",
        "triceps_brachii": "Triceps",
        "shoulders": "Shoulders",
        "traps": "Upper back",
    ]

    public static func displayName(for rawMuscleId: String, language: String = "en") -> String {
        let normalized = rawMuscleId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let mapped = mapping[normalized] {
            return L10n.string(mapped, language: language)
        }
        return normalized
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { word in
                word.prefix(1).uppercased() + word.dropFirst()
            }
            .joined(separator: " ")
    }
}

/// Maps stretch focus identifiers (`ribs`, `hips`, `spine`, etc.) into localized labels.
public enum StretchFocusFormatter {
    private static let mapping: [String: String] = [
        "ribs": "Ribs",
        "spine": "Spine",
        "hips": "Hips",
        "hamstrings": "Hamstrings",
        "shoulders": "Shoulders",
        "upper back": "Upper back",
        "chest": "Chest",
        "calves": "Calves",
        "adductors": "Adductors",
    ]

    public static func displayName(for rawFocus: String, language: String = "en") -> String {
        let normalized = rawFocus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let key = mapping[normalized] {
            return L10n.string(key, language: language)
        }
        return rawFocus.capitalized
    }
}
