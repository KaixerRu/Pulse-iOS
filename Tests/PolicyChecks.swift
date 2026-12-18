import Foundation

@main
enum PolicyChecks {
    static func main() {
        precondition(PulsePolicy.home.absoluteString == "https://pulse-track.ru/?mobile=ios")
        for value in [
            PulsePolicy.home.absoluteString, "https://pulse-track.ru",
            "https://PULSE-TRACK.RU:443/api/v1/exports/pdf", "https://pulse-track.ru?continue=@example.org"
        ] {
            let url = URL(string: value)
            precondition(PulsePolicy.isTrusted(url), value)
            precondition(PulsePolicy.canDownload(url), value)
            precondition(!PulsePolicy.isExternal(url), value)
        }

        for value in ["https://example.org/", "http://example.org:8080/jobs", "https://pulse-track.ru.example.org/"] {
            let url = URL(string: value)
            precondition(!PulsePolicy.isTrusted(url), value)
            precondition(!PulsePolicy.canDownload(url), value)
            precondition(PulsePolicy.isExternal(url), value)
        }

        let blob = URL(string: "blob:https://pulse-track.ru/3acaaf0f-576a-44c9-995a-c40f3572d7bc")
        precondition(PulsePolicy.canDownload(blob))
        precondition(!PulsePolicy.isTrusted(blob))
        precondition(!PulsePolicy.isExternal(blob))

        precondition(!PulsePolicy.isTrusted(nil))
        precondition(!PulsePolicy.canDownload(nil))
        precondition(!PulsePolicy.isExternal(nil))
        for value in [
            "/relative", "about:blank", "data:text/plain,test", "file:///test", "javascript:void(0)",
            "http://pulse-track.ru/", "https://pulse-track.ru:444/", "https://pulse-track.ru./",
            "https://user@pulse-track.ru/", "https://pulse-track.ru@example.org/",
            "https://user:pass@example.org/", "https://example.org:0/", "https://example.org:70000/",
            "blob:null/id", "blob:https://pulse-track.ru/", "blob:https://example.org/id",
            "blob:http://pulse-track.ru/id", "blob:https://pulse-track.ru.example.org/id",
            "blob:https://pulse-track.ru@other.example/id", "blob:https://pulse-track.ru:8443/id"
        ] {
            let url = URL(string: value)
            precondition(!PulsePolicy.isTrusted(url), value)
            precondition(!PulsePolicy.canDownload(url), value)
            precondition(!PulsePolicy.isExternal(url), value)
        }

        precondition(PulsePolicy.filename("Аврора — Город.txt") == "Аврора — Город.txt")
        precondition(PulsePolicy.filename("../Карта.pdf") == "Карта.pdf")
        precondition(PulsePolicy.filename(#"..\..\план.ics"#) == "план.ics")
        precondition(PulsePolicy.filename(" .profile.csv ") == "profile.csv")
        precondition(PulsePolicy.filename("a:\u{202e}b.txt") == "a__b.txt")
        precondition(PulsePolicy.filename("..") == "Pulse")
        precondition(PulsePolicy.filename("") == "Pulse")
        let long = PulsePolicy.filename(String(repeating: "я", count: 150) + ".pdf")
        precondition(long.hasSuffix(".pdf") && long.utf8.count <= 180)
        print("Pulse iOS URL and filename checks passed")
    }
}
