$version: "2.0"

namespace common

document JSONSchema

document Any

/// Internationalized text in the format {"en": "English", "zh-CN": "中文"}
map I18nText {
    key: String
    value: String
}

/// Language identifiers using English names (e.g., "english", "chinese").
/// For ISO 639-3 codes, see `LanguageCode`.
enum Language {
    ENGLISH = "english"
    CHINESE = "chinese"
    JAPANESE = "japanese"
    ARABIC = "arabic"
    FILIPINO = "filipino"
    FRENCH = "french"
    GERMAN = "german"
    INDONESIAN = "indonesian"
    ITALIAN = "italian"
    MALAY = "malay"
    PORTUGUESE = "portuguese"
    RUSSIAN = "russian"
    AFRIKAANS = "afrikaans"
    SPANISH = "spanish"
    THAI = "thai"
    TURKISH = "turkish"
    VIETNAMESE = "vietnamese"
    MULTILINGUAL = "multilingual"
}

/// ISO 639-3 language codes (e.g., "eng", "cmn", "deu").
/// For full English language names, see `Language`.
enum LanguageCode {
    /// Cantonese
    CHINESE_YUE = "yue"

    ENGLISH = "eng"

    AFRIKAANS = "afr"

    SPANISH = "spa"

    ARABIC = "ara"

    FRENCH = "fra"

    GERMAN = "deu"

    RUSSIAN = "rus"

    /// Mandarin
    CHINESE_MANDARIN = "cmn"

    PORTUGUESE = "por"

    JAPANESE = "jpn"

    /// Min Nan
    CHINESE_MINNAN = "nan"

    FILIPINO = "fil"

    INDONESIAN = "ind"

    ITALIAN = "ita"

    THAI = "tha"

    OTHER = "other"

    MALAY = "msa"

    VIETNAMESE = "vie"

    TURKISH = "tur"
}
