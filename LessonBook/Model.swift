import Foundation

enum Channel: String, Codable, CaseIterable, Identifiable {
    case messages = "Messages", whatsapp = "WhatsApp", telegram = "Telegram"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .messages: "message.fill"
        case .whatsapp: "phone.bubble.fill"
        case .telegram: "paperplane.circle.fill"
        }
    }
    var initialDraft: String {
        switch self {
        case .messages: "Hi {parent}, {children}’s outstanding lessons are listed below.\n\n{lessons}\n\nTotal due: {total}. Thank you!"
        case .whatsapp: "Hi {parent}! Here are the outstanding lessons for {children}.\n\n{lessons}\n\nThe total is {total}. Thank you!"
        case .telegram: "Hello {parent}, here’s the lesson summary for {children}.\n\n{lessons}\n\nAmount outstanding: {total}. Thank you!"
        }
    }
}

struct Contact: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var channel = Channel.messages
    var address = ""

    // Older lesson books store only the preferred channel and address.
    var linkedAddresses: [String: String]?

    var destination: String? { Self.destination(address, for: channel) }

    static func destination(_ input: String, for channel: Channel) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("https://") || value.lowercased().hasPrefix("t.me/") || value.lowercased().hasPrefix("wa.me/") {
            let source = value.lowercased().hasPrefix("https://") ? value : "https://" + value
            guard let parts = URLComponents(string: source), parts.user == nil, parts.password == nil,
                  parts.port == nil, parts.query == nil, parts.fragment == nil,
                  parts.host?.lowercased() == (channel == .telegram ? "t.me" : "wa.me"), channel != .messages else { return nil }
            let path = parts.path.split(separator: "/")
            guard path.count == 1 else { return nil }
            value = String(path[0])
            if channel == .whatsapp && !value.hasPrefix("+") { value = "+" + value }
        }
        if channel == .telegram && !value.hasPrefix("+") {
            let username = value.hasPrefix("@") ? String(value.dropFirst()) : value
            let reserved = ["share", "joinchat", "proxy", "socks", "login", "addstickers", "addemoji", "invoice", "confirmphone", "contact", "setlanguage", "boost", "addlist", "giftcode", "business", "passport", "web", "webpage", "settings", "login_url"]
            guard !reserved.contains(username.lowercased()),
                  username.range(of: "^[A-Za-z][A-Za-z0-9_]{3,31}$", options: .regularExpression) != nil else { return nil }
            return username
        }
        let number = value.filter { !" ()-.".contains($0) }
        return number.range(of: #"^\+[1-9][0-9]{5,14}$"#, options: .regularExpression) == nil ? nil : number
    }

    func address(for service: Channel) -> String? {
        let raw = service == channel ? address : linkedAddresses?[service.rawValue]
        guard let raw, let normalized = Self.destination(raw, for: service) else { return nil }
        return service == .telegram && !normalized.hasPrefix("+") ? "@" + normalized : normalized
    }

    mutating func select(_ service: Channel) {
        guard service != channel else { return }
        var addresses = linkedAddresses ?? [:]
        addresses[channel.rawValue] = address(for: channel)
        let next = address(for: service) ?? ""
        linkedAddresses = addresses
        channel = service
        address = next
    }

    mutating func link(_ raw: String, service: Channel, preferred: Bool) {
        if preferred { select(service) }
        if service == channel { address = raw }
        else {
            var addresses = linkedAddresses ?? [:]
            addresses[service.rawValue] = raw
            linkedAddresses = addresses
        }
    }

    func using(_ service: Channel) -> Contact? {
        guard let value = address(for: service) else { return nil }
        var copy = self
        copy.select(service)
        copy.address = value
        return copy
    }

    func chatURL(message: String? = nil) -> URL? {
        guard let destination, channel != .messages else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = channel == .telegram ? "t.me" : "wa.me"
        url.path = "/" + (channel == .telegram ? destination : String(destination.dropFirst()))
        if let message {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            guard let encoded = message.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            url.percentEncodedQuery = "text=" + encoded
        }
        return url.url
    }
}

struct Lesson: Identifiable, Codable, Equatable {
    var id = UUID()
    var contactID: UUID
    var child: String
    var start: Date
    var end: Date
    var fee: Decimal
    var paid = false
    func outstanding(at now: Date) -> Bool { !paid && end <= now }
}

struct Book: Codable, Equatable {
    var contacts: [Contact] = []
    var lessons: [Lesson] = []
    var drafts: [String: String] = [:]
    var currency = Locale.current.currency?.identifier ?? "USD"
    var eveningHour = 19
    var eveningMinute = 0
    var notificationsEnabled = true

    func price(_ amount: Decimal) -> String { amount.formatted(.currency(code: currency)) }
    func template(_ channel: Channel) -> String { drafts[channel.rawValue] ?? channel.initialDraft }
    func outstanding(for id: UUID, at now: Date) -> [Lesson] {
        lessons.filter { $0.contactID == id && $0.outstanding(at: now) }.sorted { $0.start < $1.start }
    }

    func message(for contact: Contact, at now: Date) -> String? {
        let entries = outstanding(for: contact.id, at: now)
        guard !entries.isEmpty else { return nil }
        let dates = entries.map { lesson in
            let date = lesson.start.formatted(date: .abbreviated, time: .omitted)
            return "• \(date) · \(lesson.child) · \(price(lesson.fee))"
        }.joined(separator: "\n")
        let fields = ["{parent}": contact.name,
                      "{children}": Set(entries.map(\.child)).sorted().joined(separator: ", "),
                      "{lessons}": dates, "{total}": price(entries.reduce(0) { $0 + $1.fee })]
        // Substitute tokens in the template only. Names can contain literal braces.
        let pattern = #/\{(?:parent|children|lessons|total)\}/#
        return template(contact.channel).replacing(pattern) { match in
            fields[String(match.output)] ?? String(match.output)
        }
    }
}

extension Calendar {
    static var planner: Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }
    func daysOfWeek(containing date: Date) -> [Date] {
        guard let start = dateInterval(of: .weekOfYear, for: date)?.start else { return [date] }
        return (0..<7).compactMap { self.date(byAdding: .day, value: $0, to: start) }
    }
}

extension Calendar {
    func monthGrid(containing day: Date) -> [Date] {
        guard let month = dateInterval(of: .month, for: day),
              let last = date(byAdding: .day, value: -1, to: month.end),
              let start = daysOfWeek(containing: month.start).first,
              let finish = daysOfWeek(containing: last).last,
              let length = dateComponents([.day], from: start, to: finish).day else { return [] }
        return (0...length).compactMap { date(byAdding: .day, value: $0, to: start) }
    }
}
