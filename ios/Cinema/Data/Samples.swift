#if DEBUG
import UIKit

extension Personal {
    /// For the screenshot test only (CinemaUITests, launched with -screenshots; never in a
    /// TestFlight build): three tickets to come, the next with an e-ticket picture.
    func addSamples() {
        guard tickets.isEmpty else { return }
        let now = Date()
        func at(hours: Double) -> String { SGT.stamp(now.addingTimeInterval(hours * 3600)) }
        let code = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
            UIColor.black.setFill()
            for i in 0..<10 {
                for j in 0..<10 where (i * 7 + j * 3) % 5 < 2 {
                    context.fill(CGRect(x: 30 + i * 24, y: 30 + j * 24, width: 24, height: 24))
                }
            }
        }
        save(Ticket(id: "sample-1", title: "La bola negra", start: at(hours: 5.7), cinema: "The Filmhouse",
                    seats: "E7, E8", ref: "FH-48213"), image: code, removeImage: false, isNew: true)
        save(Ticket(id: "sample-2", title: "Wildwood", start: at(hours: 30), cinema: "Shaw Lido · Hall 3", seats: "H12"),
             image: nil, removeImage: false, isNew: true)
        save(Ticket(id: "sample-3", title: "You Can See Everything", start: at(hours: 200), cinema: "Shaw Jewel · IMAX",
                    seats: "J9, J10"), image: nil, removeImage: false, isNew: true)
    }
}
#endif
