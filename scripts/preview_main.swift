import SwiftUI
import AppKit

@MainActor
@main
struct PreviewMain {
    static func main() {
        let snapshot = TokenPlanSnapshot(
            planName: "Essential",
            editionLabel: "个人版",
            status: "active",
            usedPercent: 22.685608835555556,
            remainingPercent: 77.31439116444444,
            primaryDateLabel: "额度重置",
            primaryDate: "2027年1月12日 09:13",
            secondaryDateLabel: "套餐到期",
            secondaryDate: "2027年3月13日",
            autoRenew: false,
            totalCredits: nil,
            remainingCredits: nil,
            addonRemaining: nil,
            fetchedAt: Date()
        )
        let store = UsageStore.shared
        store.setSnapshotForPreview(snapshot)
        let view = UsagePopoverView()
            .environmentObject(store)
            .background(Color(nsColor: .windowBackgroundColor))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        renderer.proposedSize = ProposedViewSize(width: 310, height: nil)
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            print("render failed")
            exit(1)
        }
        let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "preview.png"
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path) size=\(image.size)")
        } catch {
            print("write failed: \(error)")
            exit(1)
        }
    }
}
