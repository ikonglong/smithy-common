$version: "2.0"

namespace common

document JSONSchema

document Any

/// HTTP request header: Idempotency-Key: KG5LxwFBepaKHyUD.
///
/// This header supports idempotency for safely retrying requests without accidentally
/// performing the same operation twice. When creating or updating an object, use
/// an idempotency key. Then, if a connection error occurs, you can safely repeat
/// the request without risk of creating a second object or performing the update
/// twice.
///
/// To perform an idempotent request, provide an additional IdempotencyKey element
/// to the request options.
///
/// All `POST` requests accept idempotency keys. Don't send idempotency keys in `GET`
/// and `DELETE` requests because it has no effect. These requests are idempotent by
/// definition.
@mixin
structure IdempotencyHeader {
    /// Client-generated idempotency key. Reusing it for the same request within
    /// 24 hours replays the original response; a different request is rejected.
    @length(max: 255)
    @httpHeader("Idempotency-Key")
    @required
    idempotency_key: String
}

/// UUIDv4 identifier for a single HTTP request attempt.
@length(min: 36, max: 36)
@pattern("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
string RequestId

/// Common protocol-level members included in operation outputs.
@mixin
structure CommonOutput {
    /// HTTP response header: Request-Id: 550e8400-e29b-41d4-a716-446655440000.
    @httpHeader("Request-Id")
    @required
    request_id: RequestId
}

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
