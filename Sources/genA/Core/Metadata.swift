import AppKit
import Foundation

/// Everything genA knows about a title beyond its file.
struct MediaMetadata: Codable, Hashable {
    var title: String?
    var year: Int?
    var overview: String?
    var tagline: String?
    var genres: [String] = []
    var rating: Double?
    var contentRating: String?
    var runtime: Int?
    var studio: String?
    var provider: String = ""
    var providerURL: String?
    var poster: Data?
    var wide: Data?
    var cast: [String] = []
    var season: Int?
    var episode: Int?
    var episodeTitle: String?
    var episodeOverview: String?
    var fetchedAt: Date = Date()
    var unresolved: Bool = false

    var yearText: String? { year.map(String.init) }

    var genreText: String? {
        genres.isEmpty ? nil : genres.prefix(3).joined(separator: " · ")
    }

    var runtimeText: String? {
        guard let runtime, runtime > 0 else { return nil }
        return runtime >= 60 ? "\(runtime / 60)h \(runtime % 60)m" : "\(runtime)m"
    }

    var episodeText: String? {
        guard let season, let episode else { return nil }
        return String(format: "S%dE%02d", season, episode)
    }

    var ratingText: String? {
        guard let rating, rating > 0 else { return nil }
        return String(format: "%.1f", rating)
    }

    var summaryLine: String {
        [yearText, episodeText, genreText, runtimeText]
            .compactMap { $0 }
            .joined(separator: "  ·  ")
    }

    var isPopulated: Bool {
        overview != nil || !genres.isEmpty || poster != nil || year != nil
    }
}

/// A filename reduced to something a catalogue can be asked about.
struct MetadataQuery {
    var title: String
    var artist: String?
    var year: Int?
    var season: Int?
    var episode: Int?
    var duration: Double = 0
    var kind: MediaKind = .video
    var isMusicLike: Bool = false

    var isEpisode: Bool { season != nil && episode != nil }

    var searchText: String {
        var parts: [String] = []
        if let artist, !artist.isEmpty { parts.append(artist) }
        parts.append(title)
        return parts.joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

enum FilenameParser {
    private static let qualityTokens = "\\b(2160p|1440p|1080p|720p|480p|4k|uhd|hdr10|hdr|dv|dolby|vision|web-?dl|webrip|web|hdtv|bluray|blu-ray|brrip|bdrip|remux|x264|x265|h264|h265|hevc|av1|aac|ac3|dts|dd5|10bit|8bit|proper|repack|extended|uncut|multi|dual)\\b"

    static func parse(_ item: MediaItem) -> MetadataQuery {
        let rawName = item.title
        let lowerName = rawName.lowercased()
        let musicLike = item.kind == .audio
            || lowerName.contains("official video")
            || lowerName.contains("official music video")
            || lowerName.contains("music video")
            || lowerName.contains("lyric")
            || lowerName.contains("vevo")
            || lowerName.contains("karaoke")
            || lowerName.contains("live clip")
            || lowerName.contains("live performance")
            || lowerName.contains("live lounge")
            || lowerName.contains("live session")
            || lowerName.contains("concert")

        var text = rawName
            .replacingOccurrences(of: "[._]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)

        // Season/episode first, before release tags are stripped.
        var season: Int?
        var episode: Int?
        let episodePattern = "(?i)\\bS(\\d{1,2})\\s*[.\\-_ ]?E(\\d{1,3})\\b|\\b(\\d{1,2})x(\\d{1,3})\\b|\\bseason\\s*(\\d{1,2})\\s*episode\\s*(\\d{1,3})\\b"
        if let regex = try? NSRegularExpression(pattern: episodePattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let matchRange = Range(match.range, in: text) {
            let groups = (0..<match.numberOfRanges).map { index -> String? in
                guard let range = Range(match.range(at: index), in: text) else { return nil }
                return String(text[range])
            }
            if groups.count >= 3, let first = groups[1], let second = groups[2] {
                season = Int(first)
                episode = Int(second)
            } else if groups.count >= 5, let first = groups[3], let second = groups[4] {
                season = Int(first)
                episode = Int(second)
            } else if groups.count >= 7, let first = groups[5], let second = groups[6] {
                season = Int(first)
                episode = Int(second)
            }
            text = String(text[text.startIndex..<matchRange.lowerBound])
        }

        // Year, but never strip a title that is itself a year (e.g. 1923).
        var year: Int?
        if season == nil {
            let yearPatterns = [
                "\\(((?:19|20)\\d{2})\\)",
                "(?<![0-9])((?:19|20)\\d{2})(?=\\s+(?:2160p|1440p|1080p|720p|480p|4k|uhd|bluray|blu-ray|brrip|bdrip|webrip|web-dl|webdl|hdtv|dvdrip|remux|x264|x265|h264|h265|hevc|av1|aac|ac3|eac3|ddp|dts))",
                "((?:19|20)\\d{2})\\s*$"
            ]
            for pattern in yearPatterns {
                if let groups = firstMatch(pattern, in: text),
                   groups.count > 1, let value = groups[1], let number = Int(value) {
                    year = number
                    text = text.replacingOccurrences(of: value, with: " ", options: .regularExpression)
                    break
                }
            }
        }

        // YouTube ids, release groups and marketing parentheticals.
        text = text.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
        text = removeMarketingParentheses(text)

        // Discard everything from the first release-quality token onward.
        let words = text.split(separator: " ").map(String.init)
        if let marker = words.firstIndex(where: { isReleaseMarker($0) }), marker > 0 {
            text = words[..<marker].joined(separator: " ")
        }

        var artist = item.artist.isEmpty || item.artist == "Unknown artist" ? nil : item.artist

        if season == nil, item.kind == .audio || musicLike {
            if let range = text.range(of: " - ") {
                let left = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let right = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty {
                    if artist == nil || item.kind == .video { artist = left }
                    text = right
                }
            }
        }

        var title = text
            .replacingOccurrences(of: "(?i)\\b(official|lyric|music|hd|hq|4k|8k)\\s+(video|audio)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(official video|music video|lyric video|audio only|visuali[sz]er)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(live clip|live performance|performance video)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\s+(?:in\\s+the\\s+)?live\\s+lounge\\s*$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(mv|m/v)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[\\-_.]+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[\\-_.]+$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if title.isEmpty { title = item.title }

        if let currentArtist = artist {
            let cleaned = currentArtist
                .replacingOccurrences(of: "(?i)\\bvevo\\b", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            artist = cleaned.isEmpty ? nil : cleaned
        }

        return MetadataQuery(title: title,
                             artist: artist,
                             year: year,
                             season: season,
                             episode: episode,
                             duration: item.duration,
                             kind: item.kind,
                             isMusicLike: musicLike)
    }

    private static func isReleaseMarker(_ token: String) -> Bool {
        let value = token.lowercased().trimmingCharacters(in: .punctuationCharacters)
        let exact: Set<String> = [
            "2160p", "1440p", "1080p", "720p", "480p", "4k", "uhd", "bluray", "blu-ray",
            "brrip", "bdrip", "webrip", "web-dl", "webdl", "hdtv", "dvdrip", "remux",
            "x264", "x265", "h264", "h265", "hevc", "av1", "10bit", "8bit", "hdr",
            "hdr10", "dv", "proper", "repack", "extended", "uncut"
        ]
        if exact.contains(value) { return true }
        return value.hasPrefix("aac") || value.hasPrefix("eac3") || value.hasPrefix("ddp")
            || value.hasPrefix("dts") || value == "ac3"
    }

    private static func removeMarketingParentheses(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\([^)]*\\)") else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let inner = String(result[range]).dropFirst().dropLast()
            let lower = inner.lowercased()
            let remove = inner.isEmpty || lower.range(
                of: "official|video|audio|lyric|music|visual|karaoke|version|live|concert|tour|performance|remix|\\b4k\\b|\\bhd\\b|\\bhq\\b|\\b(19|20)\\d{2}\\b",
                options: .regularExpression
            ) != nil
            if remove {
                result.replaceSubrange(range, with: " ")
            }
        }
        return result
    }

    static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = expression.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String?] = []
        for index in 0..<match.numberOfRanges {
            guard let result = Range(match.range(at: index), in: text) else {
                groups.append(nil)
                continue
            }
            groups.append(String(text[result]))
        }
        return groups
    }
}

enum Fuzzy {
    private static let stopwords: Set<String> = [
        "the", "a", "an", "of", "and", "in", "on", "to", "for", "with", "at",
        "official", "video", "lyric", "music", "audio", "hd", "hq", "karaoke",
        "version", "live"
    ]

    static func tokens(_ text: String) -> Set<String> {
        let cleaned = text.lowercased()
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
        let parts = cleaned.split(separator: " ").map(String.init)
        return Set(parts.filter { $0.count > 1 && !stopwords.contains($0) })
    }

    static func similarity(_ left: String, _ right: String) -> Double {
        let a = tokens(left)
        let b = tokens(right)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(a.union(b).count)
    }

    static func normalized(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func year(in text: String) -> Int? {
        guard let match = FilenameParser.firstMatch("\\b(19|20)\\d{2}\\b", in: text),
              let value = match[0] else { return nil }
        return Int(value)
    }
}

enum HTTP {
    static func data(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("genA/1.0 (macOS media player)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<400).contains(http.statusCode) else { return nil }
        return data
    }
}

enum HTMLText {
    static func plain(_ html: String?) -> String? {
        guard var text = html, !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = [
            "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&#x27;": "'",
            "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " ",
            "&mdash;": "—", "&ndash;": "–", "&hellip;": "…", "&#8217;": "’"
        ]
        for (key, value) in entities {
            text = text.replacingOccurrences(of: key, with: value)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum MediaImages {
    static func download(_ source: String?, maxDimension: CGFloat) async -> Data? {
        guard let source, let url = URL(string: source) else { return nil }
        guard let data = await HTTP.data(url), data.count > 512,
              let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return ImageTools.jpeg(from: cgImage, maxDimension: maxDimension)
    }
}

// MARK: - TVmaze

private struct TVMazeSearch: Decodable {
    let score: Double?
    let show: TVMazeShow
}

private struct TVMazeShow: Decodable {
    let id: Int
    let name: String
    let premiered: String?
    let genres: [String]?
    let summary: String?
    let image: TVMazeImage?
    let network: TVMazeWeb?
    let webChannel: TVMazeWeb?
    let averageRuntime: Int?
    let runtime: Int?
    let rating: TVMazeRating?
    let externals: TVMazeExternals?
}

private struct TVMazeImage: Decodable {
    let medium: String?
    let original: String?
}

private struct TVMazeWeb: Decodable {
    let name: String?
}

private struct TVMazeRating: Decodable {
    let average: Double?
}

private struct TVMazeExternals: Decodable {
    let imdb: String?
}

private struct TVMazeEpisode: Decodable {
    let name: String?
    let summary: String?
    let image: TVMazeImage?
}

private struct TVMazeCast: Decodable {
    let character: TVMazeCharacter?
    let person: TVMazePerson?
}

private struct TVMazeCharacter: Decodable {
    let name: String?
}

private struct TVMazePerson: Decodable {
    let name: String?
}

enum TVMazeProvider {
    static func fetch(query: MetadataQuery) async -> MediaMetadata? {
        let results = await search(query.title)
        guard let best = choose(results, query: query) else { return nil }
        let show = best.show

        var meta = MediaMetadata()
        meta.title = show.name
        meta.year = Fuzzy.year(in: show.premiered ?? "")
        meta.overview = HTMLText.plain(show.summary)
        meta.genres = show.genres ?? []
        meta.studio = show.network?.name ?? show.webChannel?.name
        meta.rating = show.rating?.average
        meta.runtime = show.averageRuntime ?? show.runtime
        meta.provider = "TVmaze"
        meta.providerURL = "https://www.tvmaze.com/shows/\(show.id)"
        meta.season = query.season
        meta.episode = query.episode
        if let original = show.image?.original,
           let data = await MediaImages.download(original, maxDimension: 900) {
            meta.poster = data
        }
        if let season = query.season, let number = query.episode,
           let detail = await episode(show: show.id, season: season, number: number) {
            meta.episodeTitle = detail.name
            meta.episodeOverview = HTMLText.plain(detail.summary)
            if let original = detail.image?.original,
               let data = await MediaImages.download(original, maxDimension: 1600) {
                meta.wide = data
            }
        }
        meta.cast = await cast(show: show.id)
        if meta.overview == nil { meta.overview = meta.episodeOverview }
        meta.unresolved = !meta.isPopulated
        return meta
    }

    private static func search(_ text: String) async -> [TVMazeSearch] {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.tvmaze.com/search/shows?q=\(encoded)"),
              let data = await HTTP.data(url) else { return [] }
        return (try? JSONDecoder().decode([TVMazeSearch].self, from: data)) ?? []
    }

    private static func choose(_ results: [TVMazeSearch], query: MetadataQuery) -> TVMazeSearch? {
        guard !results.isEmpty else { return nil }
        var best: (value: TVMazeSearch, score: Double)?
        for result in results {
            let similarity = Fuzzy.similarity(query.title, result.show.name)
            var score = similarity + (result.score ?? 0) * 0.15
            if Fuzzy.normalized(query.title) == Fuzzy.normalized(result.show.name) {
                score += 0.60
            } else if Fuzzy.normalized(result.show.name).contains(Fuzzy.normalized(query.title)) {
                score += 0.18
            }

            if let premiered = result.show.premiered,
               let year = Fuzzy.year(in: premiered),
               let target = query.year, abs(year - target) > 1 {
                score -= 0.18
            }

            if let average = result.show.averageRuntime,
               query.duration > 0, !query.isEpisode,
               abs(Double(average) - query.duration) > max(15, query.duration * 0.3) {
                score -= 0.16
            }

            if query.isEpisode, result.show.averageRuntime == nil {
                score -= 0.05
            }

            if best == nil || score > best!.score {
                best = (result, score)
            }
        }
        guard let best, best.score > 0.40 else { return nil }
        return best.value
    }

    private static func episode(show: Int, season: Int, number: Int) async -> TVMazeEpisode? {
        guard let url = URL(string: "https://api.tvmaze.com/shows/\(show)/episodebynumber?season=\(season)&number=\(number)"),
              let data = await HTTP.data(url) else { return nil }
        return try? JSONDecoder().decode(TVMazeEpisode.self, from: data)
    }

    private static func cast(show: Int) async -> [String] {
        guard let url = URL(string: "https://api.tvmaze.com/shows/\(show)/cast"),
              let data = await HTTP.data(url),
              let entries = try? JSONDecoder().decode([TVMazeCast].self, from: data) else { return [] }
        return entries.prefix(6).compactMap { entry in
            guard let person = entry.person?.name else { return nil }
            if let character = entry.character?.name, !character.isEmpty {
                return "\(person) · \(character)"
            }
            return person
        }
    }
}

// MARK: - Wikipedia

private struct WikiSearch: Decodable {
    let pages: [WikiPage]
}

private struct WikiPage: Decodable {
    let id: Int?
    let key: String?
    let title: String
    let description: String?
    let excerpt: String?
    let thumbnail: WikiThumbnail?
}

private struct WikiThumbnail: Decodable {
    let url: String?
}

private struct WikiDetail: Decodable {
    struct Query: Decodable {
        let pages: [WikiDetailPage]
    }
    let query: Query
}

private struct WikiDetailPage: Decodable {
    let title: String
    let extract: String?
    let thumbnail: WikiThumbnail?
    let original: WikiThumbnail?
}

enum WikipediaProvider {
    static func fetch(query: MetadataQuery) async -> MediaMetadata? {
        let pages = await search(query.title)
        guard let page = choose(pages, query: query) else { return nil }
        guard let detail = await detail(title: page.title), let extract = detail.extract, !extract.isEmpty else { return nil }

        var meta = MediaMetadata()
        meta.title = cleanTitle(detail.title)
        meta.overview = extract
        meta.season = query.season
        meta.episode = query.episode
        meta.year = year(from: extract) ?? query.year ?? Fuzzy.year(in: page.description ?? "")
        meta.genres = genres(from: page.description ?? "", extract: extract)
        meta.contentRating = contentRating(from: extract)
        meta.runtime = runtime(from: extract)
        meta.tagline = page.description
        meta.provider = "Wikipedia"
        meta.providerURL = "https://en.wikipedia.org/wiki/\(page.title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? page.title)"
        if let original = detail.original?.url,
           let data = await MediaImages.download(original, maxDimension: 900) {
            meta.poster = data
        } else if let thumbnail = detail.thumbnail?.url,
                  let data = await MediaImages.download(thumbnail, maxDimension: 900) {
            meta.poster = data
        }

        // The page API omits non-free poster art, so read the infobox itself.
        if let box = await infobox(title: page.title) {
            if meta.poster == nil, let poster = box.poster,
               let data = await MediaImages.download(poster.absoluteString, maxDimension: 900) {
                meta.poster = data
            }
            meta.cast = box.cast
            if meta.runtime == nil { meta.runtime = box.runtime }
        }

        meta.unresolved = !meta.isPopulated
        return meta
    }

    private struct Infobox {
        var poster: URL?
        var cast: [String] = []
        var runtime: Int?
    }

    private static func infobox(title: String) async -> Infobox? {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/wiki/\(encoded)"),
              let data = await HTTP.data(url),
              let html = String(data: data, encoding: .utf8) else { return nil }

        var box = Infobox()

        if let imageBlock = slice(html, after: "class=\"infobox-image\"", to: "</td>"),
           let raw = firstGroup("<img[^>]+src=\"([^\"]+)\"", in: imageBlock) {
            var cleaned = decode(raw)
            if let query = cleaned.firstIndex(of: "?") { cleaned = String(cleaned[..<query]) }
            if cleaned.hasPrefix("//") { cleaned = "https:" + cleaned }
            box.poster = URL(string: cleaned)
        }

        if let castBlock = slice(html, after: "Starring", to: "</td>") {
            box.cast = matches("<li>(.*?)</li>", in: castBlock)
                .map { decode(stripTags($0)).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if box.cast.isEmpty {
                box.cast = matches("<a[^>]*>(.*?)</a>", in: castBlock)
                    .map { decode(stripTags($0)).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        }

        if let runtimeBlock = slice(html, after: "Running time", to: "</td>") {
            let text = stripTags(runtimeBlock)
            if let hours = firstGroup("([0-9]{1,2})\\s*hour", in: text), let value = Int(hours) {
                let minutes = firstGroup("hour[s]?\\s*([0-9]{1,2})", in: text).flatMap { Int($0) } ?? 0
                box.runtime = value * 60 + minutes
            } else if let minutes = firstGroup("([0-9]{1,3})\\s*minute", in: text), let value = Int(minutes) {
                box.runtime = value
            }
        }

        return box
    }

    private static func slice(_ text: String, after marker: String, to end: String) -> String? {
        guard let start = text.range(of: marker) else { return nil }
        guard let stop = text.range(of: end, range: start.upperBound..<text.endIndex) else { return nil }
        return String(text[start.upperBound..<stop.lowerBound])
    }

    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let value = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[value])
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > 1, let value = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[value])
        }
    }

    private static func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    }

    private static func decode(_ text: String) -> String {
        var clean = text
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&nbsp;": " ", "&ndash;": "–"]
        for (entity, value) in entities {
            clean = clean.replacingOccurrences(of: entity, with: value)
        }
        return clean
    }

    private static func search(_ text: String) async -> [WikiPage] {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://en.wikipedia.org/w/rest.php/v1/search/page?q=\(encoded)&limit=6"),
              let data = await HTTP.data(url),
              let decoded = try? JSONDecoder().decode(WikiSearch.self, from: data) else { return [] }
        return decoded.pages
    }

    private static func choose(_ pages: [WikiPage], query: MetadataQuery) -> WikiPage? {
        let filmWords = ["film", "television series", "tv series", "miniseries", "web series", "series"]
        var best: (page: WikiPage, score: Double)?
        for page in pages {
            let description = (page.description ?? "").lowercased()
            guard filmWords.contains(where: { description.contains($0) }) else { continue }
            let rejected = ["song", "album", "book", "score", "soundtrack", "poem", "novel", "video game", "comic"]
            guard !rejected.contains(where: { description.contains($0) }) else { continue }

            var score = Fuzzy.similarity(query.title, page.title)
            let cleanPage = cleanTitle(page.title)
            if Fuzzy.normalized(query.title) == Fuzzy.normalized(cleanPage) {
                score += 0.55
            } else if Fuzzy.normalized(cleanPage).contains(Fuzzy.normalized(query.title)) {
                score += 0.18
            }
            if description.contains("film by") || description.contains("directed by") {
                score += 0.15
            }
            if let targetYear = query.year {
                if description.contains(String(targetYear)) { score += 0.25 }
                else if let textYear = year(from: page.excerpt ?? ""), abs(textYear - targetYear) <= 1 { score += 0.1 }
            }
            if description.contains("film") && query.isEpisode { score -= 0.3 }
            if description.contains("series") && !query.isEpisode { score -= 0.02 }

            if best == nil || score > best!.score {
                best = (page, score)
            }
        }
        guard let best, best.score > 0.22 else { return nil }
        return best.page
    }

    private static func cleanTitle(_ title: String) -> String {
        title.replacingOccurrences(
            of: "\\s*\\((?:\\d{4}\\s+)?(?:film|movie|TV series|television series|miniseries|web series|series|TV program|television program)\\)$",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        .trimmingCharacters(in: .whitespaces)
    }

    private static func detail(title: String) async -> WikiDetailPage? {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&prop=pageimages%7Cextracts&piprop=original%7Cthumbnail&pithumbsize=1000&exintro=1&explaintext=1&redirects=1&titles=\(encoded)"),
              let data = await HTTP.data(url),
              let decoded = try? JSONDecoder().decode(WikiDetail.self, from: data),
              let page = decoded.query.pages.first else { return nil }
        return page
    }

    private static func year(from text: String) -> Int? {
        guard let match = FilenameParser.firstMatch("\\b(19|20)\\d{2}\\b", in: String(text.prefix(400))),
              let value = match[0] else { return nil }
        return Int(value)
    }

    private static func genres(from description: String, extract: String) -> [String] {
        let known: [(String, String)] = [
            ("animated", "Animation"), ("animation", "Animation"),
            ("science fiction", "Science Fiction"), ("sci-fi", "Science Fiction"),
            ("documentary", "Documentary"), ("horror", "Horror"),
            ("thriller", "Thriller"), ("comedy", "Comedy"), ("drama", "Drama"),
            ("action", "Action"), ("romance", "Romance"), ("fantasy", "Fantasy"),
            ("mystery", "Mystery"), ("musical", "Musical"), ("adventure", "Adventure"),
            ("crime", "Crime"), ("family", "Family"), ("war", "War"),
            ("western", "Western"), ("biographical", "Biography"), ("biography", "Biography"),
            ("sport", "Sport"), ("noir", "Noir"), ("superhero", "Superhero")
        ]
        let haystack = (description + " " + String(extract.prefix(300))).lowercased()
        var result: [String] = []
        for (needle, label) in known where haystack.contains(needle) && !result.contains(label) {
            result.append(label)
        }
        return result
    }

    private static func contentRating(from extract: String) -> String? {
        guard let match = FilenameParser.firstMatch("(?i)rated\\s+(G|PG-13|PG|R|NC-17|TV-[A-Z0-9]+|M|MA15\\+|12A)", in: extract) else { return nil }
        return match[1]?.uppercased()
    }

    private static func runtime(from extract: String) -> Int? {
        guard let match = FilenameParser.firstMatch("(?i)(?:running time|runtime)[^0-9]{0,24}(\\d{1,3})\\s*minutes", in: extract),
              let value = match[1], let minutes = Int(value) else { return nil }
        return minutes
    }
}

// MARK: - Apple Music

private struct ITunesResponse: Decodable {
    let results: [ITunesResult]
}

private struct ITunesResult: Decodable {
    let trackName: String?
    let artistName: String?
    let collectionName: String?
    let releaseDate: String?
    let primaryGenreName: String?
    let artworkUrl100: String?
    let trackTimeMillis: Int?
    let longDescription: String?
    let contentAdvisoryRating: String?
    let trackViewUrl: String?
}

enum ITunesProvider {
    static func fetch(query: MetadataQuery, entity: String) async -> MediaMetadata? {
        let term = sanitized(query.searchText)
        var results = await search(term: term, entity: entity)
        if choose(results, query: query) == nil, query.artist != nil {
            results += await search(term: sanitized(query.title), entity: entity)
        }

        var best = choose(results, query: query)
        if best == nil, entity == "musicVideo" {
            // Apple often carries the song but not the official video.
            var songs = await search(term: term, entity: "song")
            if choose(songs, query: query) == nil {
                songs += await search(term: sanitized(query.title), entity: "song")
            }
            best = choose(songs, query: query)
        }
        guard let best else { return nil }

        var meta = MediaMetadata()
        meta.title = best.trackName
        meta.overview = HTMLText.plain(best.longDescription)
        if meta.overview == nil, let album = best.collectionName, !album.isEmpty {
            meta.overview = "From the album “\(album)”."
        }
        meta.year = year(from: best.releaseDate)
        meta.genres = best.primaryGenreName.map { [$0] } ?? []
        meta.contentRating = best.contentAdvisoryRating
        meta.runtime = best.trackTimeMillis.map { max(1, $0 / 60_000) }
        meta.studio = best.artistName
        meta.cast = [best.artistName].compactMap { $0 }
        meta.provider = "Apple Music"
        meta.providerURL = best.trackViewUrl
        if let artwork = best.artworkUrl100 {
            let original = artwork.replacingOccurrences(of: "/100x100bb", with: "/1000x1000bb")
            if let data = await MediaImages.download(original, maxDimension: 1000) {
                meta.poster = data
            }
        }
        meta.unresolved = !meta.isPopulated
        return meta
    }

    private static func search(term: String, entity: String) async -> [ITunesResult] {
        guard !term.isEmpty,
              let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=\(entity)&limit=12&country=US"),
              let data = await HTTP.data(url),
              let decoded = try? JSONDecoder().decode(ITunesResponse.self, from: data) else { return [] }
        return decoded.results
    }

    private static func choose(_ results: [ITunesResult], query: MetadataQuery) -> ITunesResult? {
        let asked = Fuzzy.normalized(query.title)
        let artist = query.artist.map(Fuzzy.normalized)
        var best: (value: ITunesResult, score: Double)?

        for result in results {
            guard let trackName = result.trackName, let resultArtist = result.artistName else { continue }
            let candidate = Fuzzy.normalized(trackName)
            var score = 0.0

            if !asked.isEmpty, !candidate.isEmpty {
                if candidate == asked {
                    score += 0.80
                } else if candidate.contains(asked) {
                    score += 0.65 * Double(asked.count) / Double(max(candidate.count, 1))
                } else if asked.contains(candidate) {
                    score += 0.65 * Double(candidate.count) / Double(max(asked.count, 1))
                } else {
                    // A different title is only a weak signal, never for longer titles.
                    if asked.split(separator: " ").count >= 3 { continue }
                    score += Fuzzy.similarity(query.title, trackName) * 0.35
                }
            }

            if let artist, !artist.isEmpty {
                let artistScore = Fuzzy.similarity(artist, resultArtist)
                guard artistScore > 0.12 else { continue }
                score += artistScore * 0.30
            }

            if best == nil || score > best!.score {
                best = (result, score)
            }
        }

        let threshold = artist == nil ? 0.45 : 0.32
        guard let best, best.score >= threshold else { return nil }
        return best.value
    }

    private static func sanitized(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func year(from releaseDate: String?) -> Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }
}

// MARK: - Coordinator

enum MetadataClient {
    static func fetch(for item: MediaItem) async -> MediaMetadata {
        let query = FilenameParser.parse(item)
        var fallback = MediaMetadata()
        fallback.title = query.title
        fallback.year = query.year
        fallback.season = query.season
        fallback.episode = query.episode
        fallback.provider = "Filename"
        fallback.unresolved = true
        if let artist = query.artist, !artist.isEmpty {
            fallback.studio = artist
            fallback.cast = [artist]
        }

        if query.kind == .audio {
            if let song = await ITunesProvider.fetch(query: query, entity: "song"), song.isPopulated {
                return song
            }
            return fallback
        }

        if query.isEpisode, let show = await TVMazeProvider.fetch(query: query), show.isPopulated {
            return show
        }
        if query.isMusicLike,
           let music = await ITunesProvider.fetch(query: query, entity: "musicVideo"),
           music.isPopulated {
            return music
        }
        if let film = await WikipediaProvider.fetch(query: query), film.isPopulated {
            return film
        }
        if !query.isEpisode, let show = await TVMazeProvider.fetch(query: query), show.isPopulated {
            return show
        }
        if query.isEpisode, let film = await WikipediaProvider.fetch(query: query), film.isPopulated {
            return film
        }
        if let music = await ITunesProvider.fetch(query: query, entity: "musicVideo"), music.isPopulated {
            return music
        }
        return fallback
    }
}
