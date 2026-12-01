import AppKit
import MiaoRightShared
import SwiftUI

/// 开源鸣谢：固定英文展示，不随界面语言切换。
struct OpenSourceAcknowledgements: View {
    private struct Entry: Identifiable {
        let id = UUID()
        let name: String
        let license: String
        let summary: String
        let url: String?
    }

    private let entries: [Entry] = [
        Entry(
            name: "7-Zip 26.06",
            license: "GNU LGPL 2.1 with unRAR restriction",
            summary: "Command line archiver bundled for ZIP, 7-Zip and TAR.GZ support.",
            url: "https://www.7-zip.org"
        ),
        Entry(
            name: "Dufs 0.47.0",
            license: "MIT OR Apache-2.0",
            summary: "File server behind LAN sharing, with MiaoRight modifications for multi-root routing and permissions.",
            url: "https://github.com/sigoden/dufs"
        ),
        Entry(
            name: "Rust crates used by Dufs",
            license: "MIT / Apache-2.0 and per-crate terms",
            summary: "Full license texts for every crate ship with the app.",
            url: nil
        ),
        Entry(
            name: "libarchive",
            license: "BSD 2-Clause",
            summary: "System library used to read archive directories for Quick Look previews.",
            url: "https://www.libarchive.org"
        ),
        Entry(
            name: "MiaoRight",
            license: "MIT",
            summary: "Copyright © 2026 legjs and MiaoRight contributors.",
            url: "https://github.com/legjs/MiaoRight"
        )
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(entry.name).font(.system(size: 12, weight: .medium))
                        Text(entry.license).font(.system(size: 10)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        if let url = entry.url, let link = URL(string: url) {
                            Button("Source") { NSWorkspace.shared.open(link) }
                                .buttonStyle(.link)
                                .font(.system(size: 10))
                        }
                    }
                    Text(entry.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 7)
                if entry.id != entries.last?.id { Divider() }
            }

            HStack(spacing: 8) {
                Button("View full license texts") { openNotices() }
                    .controlSize(.small)
                Text("Third-party notices")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            .padding(.top, 12)
        }
    }

    private func openNotices() {
        if let url = Bundle.main.url(
            forResource: "THIRD-PARTY-NOTICES",
            withExtension: "txt",
            subdirectory: "ThirdParty"
        ) {
            NSWorkspace.shared.open(url)
        }
    }
}
