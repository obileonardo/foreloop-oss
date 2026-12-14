import Foundation

/// The instrument cluster and reading surface share a neutral scale in every Look.
/// The red signal marks position, keyboard focus or a warning, never ordinary text.
public struct PilotTones: Equatable, Sendable {
    /// The window: the ground under the bands, the tapes and the Space tabs.
    public let ground: String
    /// Solid instrument backing. Scene lighting in a reference is not a UI tint.
    public var glass: String { "#0E0E0E" }
    public var missingTape: String { bracket }
    /// Panels drawn on the ground: a side panel, a modal's frame.
    public let panel: String
    /// A sheet's own background inside its frame.
    public let sheet: String
    /// The terminal's canvas.
    public let terminal: String
    /// Text and values.
    public let ink: String
    /// Quieter text: tape numbers, ruler numbers, idle tabs, footer lines.
    public let secondary: String
    /// Micro labels (PROJECT, BRANCH, 5H) and the rulers' major ticks.
    public let mist: String
    /// Minor ticks, outlines of buttons and fields: neutral at 3:1 or better.
    public let bracket: String
    /// The signal: keyboard focus, the pointer boxes, the notch under the active tab, the threshold needle.
    public let signal: String
    /// A primary button's fill and its label.
    public let primary: String
    public let primaryInk: String
    /// A running session's mark.
    public let ok: String
    /// Warnings and errors.
    public let alert: String
    /// A tape’s empty run.
    public let trough: String
    /// Rules and dividers that no control depends on: the car's base lines.
    public let rule: String
    /// The measured part of a scale.
    public let fill: String
    /// The graduations over the fill.
    public let fillTick: String
    /// The 5 and 10 percent graduations over the empty run: the car's grey.
    public let tick: String
    /// The 1 percent graduations over the empty run, barely off the trough.
    public let fineTick: String
    /// The scale's rule beside the bar: the charge scale's grey top rule, turned.
    public let scaleRule: String

    public init(ground: String, panel: String, sheet: String, terminal: String, ink: String, secondary: String,
                mist: String, bracket: String, signal: String, primary: String, primaryInk: String, ok: String,
                alert: String, trough: String, rule: String, fill: String, fillTick: String, tick: String,
                fineTick: String, scaleRule: String) {
        self.ground = ground
        self.panel = panel
        self.sheet = sheet
        self.terminal = terminal
        self.ink = ink
        self.secondary = secondary
        self.mist = mist
        self.bracket = bracket
        self.signal = signal
        self.primary = primary
        self.primaryInk = primaryInk
        self.ok = ok
        self.alert = alert
        self.trough = trough
        self.rule = rule
        self.fill = fill
        self.fillTick = fillTick
        self.tick = tick
        self.fineTick = fineTick
        self.scaleRule = scaleRule
    }

    /// Neutral steps from the PFD, race telemetry and mono log references.
    /// The red is the selected Space reference's small signal colour.
    public static let roadster = PilotTones(
        ground: "#050505", panel: "#111111", sheet: "#141414", terminal: "#050505",
        ink: "#F1F1F1", secondary: "#B1B1B1", mist: "#8D8D8D", bracket: "#777777", signal: "#F03132",
        primary: "#F1F1F1", primaryInk: "#050505", ok: "#C6C6C6", alert: "#F03132",
        trough: "#191919", rule: "#333333", fill: "#C6C6C6", fillTick: "#777777", tick: "#777777",
        fineTick: "#3B3B3B", scaleRule: "#3B3B3B")

    /// The palette every surface in the Roadster window wears, sheets, menus and the inspector included, as Severance
    /// and Silo dress theirs.
    public var layoutPalette: LayoutPalette {
        LayoutPalette(ink: ink, secondary: secondary, line: bracket, focus: signal, surface: ground, raised: panel,
                      accent: primary, accentInk: primaryInk)
    }

    /// The terminal inside Roadster: neutral text and cursor, and a selection drawn as the inverse plate.
    /// Programs keep their own ANSI colours, lifted to a minimum contrast where they would be too faint.
    public func terminalLook(from look: WorkspaceLook) -> WorkspaceLook {
        var screen = look
        screen.foreground = ink
        screen.background = terminal
        screen.cursorColor = ink
        screen.selectionBackground = primary
        screen.selectionForeground = ground
        screen.opacity = 1
        screen.blur = 0
        return screen
    }

    /// A tape's graduations and rule as drawn. The car's own tints by default; under Increase Contrast every one holds
    /// 3:1 (the bracket over the empty run, the ground over the fill).
    public struct Graduation: Equatable, Sendable {
        public let tick: String
        public let fineTick: String
        public let fillTick: String
        public let alertFillTick: String
        public let scaleRule: String
    }

    public func graduation(increased: Bool) -> Graduation {
        increased
            ? Graduation(tick: bracket, fineTick: bracket, fillTick: ground, alertFillTick: ground, scaleRule: bracket)
            : Graduation(tick: tick, fineTick: fineTick, fillTick: fillTick, alertFillTick: ground, scaleRule: scaleRule)
    }

    /// Keep large selections neutral. A narrow marker identifies the active row.
    public var activeTile: String { "#313131" }

    /// The text on a filled alert plate: the ground's black on the full red, or white, whichever reads better.
    public var alertInk: String {
        let dark = ContrastChecker.contrastRatio(foregroundHex: ground, backgroundHex: alert) ?? 0
        let white = ContrastChecker.contrastRatio(foregroundHex: "#FFFFFF", backgroundHex: alert) ?? 0
        return dark >= white ? ground : "#FFFFFF"
    }

    /// The status word (RUNNING) beside its mark: the running tone where it passes as text on the ground, else the ink.
    public var statusWord: String {
        (ContrastChecker.contrastRatio(foregroundHex: ok, backgroundHex: ground) ?? 0) >= 4.5 ? ok : ink
    }

    /// Every text pair the HUD draws, as (name, foreground, background); each needs 4.5:1.
    public var textPairs: [(String, String, String)] {
        let surfaces = [("ground", ground), ("panel", panel), ("sheet", sheet), ("glass", glass)]
        var pairs: [(String, String, String)] = []
        for (surface, background) in surfaces {
            pairs += [("ink on \(surface)", ink, background), ("secondary on \(surface)", secondary, background),
                      ("mist on \(surface)", mist, background)]
        }
        pairs += [("status word on ground", statusWord, ground), ("status word on panel", statusWord, panel),
                  ("primary label", primaryInk, primary),
                  ("alert plate label", alertInk, alert), ("warning on panel", alert, panel), ("warning on sheet", alert, sheet),
                  ("pointer value on panel", ink, panel), ("pointer on tape", ground, ink),
                  ("warning pointer value on its plate", alertInk, alert), ("active tile label", ink, activeTile),
                  ("active tile code", secondary, activeTile), ("terminal text", ink, terminal),
                  ("terminal selection", ground, primary), ("terminal search match", ground, fill)]
        return pairs
    }

    /// Every boundary and meaningful graphic, as (name, foreground, background); each needs 3:1.
    public var boundaryPairs: [(String, String, String)] {
        let surfaces = [("ground", ground), ("panel", panel), ("sheet", sheet)]
        var pairs: [(String, String, String)] = []
        for (surface, background) in surfaces {
            pairs += [("bracket on \(surface)", bracket, background), ("signal on \(surface)", signal, background),
                      ("alert plate on \(surface)", alert, background)]
        }
        pairs += [("running mark on ground", ok, ground), ("threshold on glass", ink, glass),
                  ("dial fill on glass", fill, glass), ("tick on glass", bracket, glass), ("major ruler tick on ground", mist, ground),
                  ("pointer outline on ground", signal, ground), ("pointer outline on glass", signal, glass),
                  ("unavailable tape on glass", missingTape, glass), ("charge segment", fill, rule),
                  ("charge warning", alert, rule)]
        // A scale or warning must remain legible where the bar meets the trough.
        pairs += [("tape fill on trough", fill, trough), ("alert fill on trough", alert, trough),
                  ("needle on trough", signal, trough), ("needle keyline on fill", ground, fill),
                  ("needle keyline on alert fill", ground, alert), ("tick on alert fill", ground, alert)]
        let raised = graduation(increased: true)
        pairs += [("Increase Contrast tick on trough", raised.tick, trough),
                  ("Increase Contrast tick on fill", raised.fillTick, fill),
                  ("Increase Contrast scale rule on ground", raised.scaleRule, ground)]
        return pairs
    }

    /// Minor graduations and the empty rule supplement the labelled pointer and threshold.
    /// Increase Contrast lifts the graduations to 3:1.
    public var decorativePairs: [(String, String, String)] {
        [("tick on fill", fillTick, fill), ("5 and 10 percent tick on trough", tick, trough),
         ("1 percent tick on trough", fineTick, trough), ("scale rule on ground", scaleRule, ground),
         ("base line on ground", rule, ground)]
    }
}
