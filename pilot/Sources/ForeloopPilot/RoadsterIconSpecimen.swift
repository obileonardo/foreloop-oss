import SwiftUI
import ForeloopCore

/// Group the real masks by use, with the band and panel sizes beside each other.
struct RoadsterIconSpecimen: View {
    private let banks: [(String, [(WorkspaceIcon, String)])] = [
        ("Instruments", [(.sidebar, "Meters"), (.activity, "Signal"), (.clock, "Time"), (.memory, "Memory"),
                         (.alert, "Warning"), (.approval, "Request"), (.shield, "Approved"), (.lock, "Locked")]),
        ("Spaces", [(.terminal, "Shell"), (.bot, "Agent"), (.channel, "Channel"), (.skill, "Skill"),
                    (.mcp, "MCP"), (.plug, "Connect"), (.play, "Run"), (.stop, "Stop")]),
        ("Projects", [(.folder, "Project"), (.gitFolder, "Repo"), (.branch, "Branch"), (.workflow, "Workflow"),
                      (.file, "File"), (.sourceFile, "Source"), (.history, "History"), (.search, "Find")]),
        ("Actions", [(.plus, "Add"), (.pencil, "Edit"), (.copy, "Copy"), (.trash, "Delete"),
                     (.download, "Install"), (.upload, "Export"), (.refresh, "Refresh"), (.externalLink, "Open")]),
        ("Display", [(.presets, "Layout"), (.columns, "Columns"), (.rows, "Rows"), (.maximize, "Expand"),
                     (.looks, "Looks"), (.layers, "Surface"), (.type, "Type"), (.cursor, "Cursor")]),
        ("Controls", [(.settings, "Settings"), (.bell, "Alert"), (.command, "Keys"), (.question, "Help"),
                      (.chevron, "Menu"), (.chevronRight, "Next"), (.done, "Accept"), (.close, "Close")])
    ]

    var body: some View {
        Grid(alignment: .center, horizontalSpacing: 20, verticalSpacing: 21) {
            ForEach(banks, id: \.0) { name, entries in
                GridRow {
                    Text(verbatim: name.uppercased())
                        .font(PilotType.value(11)).tracking(1.2)
                        .foregroundStyle(Color(hex: PilotTones.roadster.secondary))
                        .gridColumnAlignment(.leading)
                    ForEach(entries, id: \.0) { icon, label in
                        VStack(spacing: 7) {
                            HStack(alignment: .center, spacing: 5) {
                                ForEach([CGFloat(13), 28], id: \.self) { size in
                                    CapsaGlyph(icon: icon, style: .solid, size: size, layout: .roadster)
                                    CapsaGlyph(icon: icon, style: .line, size: size, layout: .roadster)
                                }
                            }
                            Text(verbatim: label.uppercased()).font(PilotType.value(10)).tracking(0.9)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Color(hex: PilotTones.roadster.signal))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: PilotTones.roadster.ground))
        .environment(\.colorScheme, .dark)
    }
}
