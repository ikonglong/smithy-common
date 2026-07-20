$version: "2.0"

namespace common

// Smithy does not permit binding the `Authorization` header with `@httpHeader`.
// Model authentication on the service or operation with standard traits such as
// `@httpBearerAuth` or `@httpApiKeyAuth` instead. See:
// https://smithy.io/2.0/spec/http-bindings.html#restricted-http-headers
// https://smithy.io/2.0/spec/authentication-traits.html

document JSONSchema

document Any

/// Adds the `Idempotency-Key` request header to a write operation that supports
/// safe retries.
///
/// A client generates one key for a logical operation and reuses that key for
/// retries of the same request. During the 24-hour retention period, the service
/// replays the original response for the same request and rejects a key reused
/// with a different request.
///
/// Apply this mixin only when the service implements that contract. Do not apply
/// it to `GET` or `DELETE` operations, which are idempotent by definition.
@mixin
structure IdempotencyHeader {
    /// Client-generated key for one logical operation.
    @length(max: 255)
    @httpHeader("Idempotency-Key")
    @required
    idempotency_key: String
}

/// Lowercase UUIDv4 identifier for a single HTTP request attempt.
@length(min: 36, max: 36)
@pattern("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
string RequestId

/// Common HTTP response members for operation outputs.
@mixin
structure CommonOutput {
    /// Identifier returned in the `Request-Id` response header.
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
