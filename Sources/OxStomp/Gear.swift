/// The real equipment behind each of the pedal's models. Only names: the pedal is still addressed by its own ids and positions.
enum Gear {
    struct Cab { let size, cabinet, speaker, about, original: String }
    /// By the pedal's id.
    static let cabs: [String: Cab] = [
        "1x10_black_cha": .init(size: "1x10", cabinet: "Fender Super Champ", speaker: "Fender Blue", about: "Fender Super Champ with a vintage Fender “Blue”", original: "1x10 Black Cha"),
        "1x12_tweed_jp12": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Jensen P12R", about: "’55 Fender Tweed Deluxe with a vintage Jensen P12R", original: "1x12 Blue J"),
        "1x12_tweed_gb25": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Celestion Greenback", about: "’55 Fender Tweed Deluxe with a vintage Celestion “Greenback”", original: "1x12 GB25"),
        "1x12_tweed_bluc15": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Celestion Blue", about: "’55 Fender Tweed Deluxe with a reissue Celestion Alnico “Blue”", original: "1x12 Blu 15"),
        "1x12_black_lux": .init(size: "1x12", cabinet: "Fender Deluxe Reverb", speaker: "Oxford 12K5-6", about: "Mid-’60s Fender Deluxe Reverb with a vintage Oxford 12K5-6", original: "1x12 Black D-ux"),
        "1x12_black_gb30": .init(size: "1x12", cabinet: "Fender Princeton II", speaker: "Celestion G12H", about: "Fender Princeton II with a Celestion G12H", original: "1x12 Black GB30"),
        "1x12_redHK_JBLG125": .init(size: "1x12", cabinet: "Custom “D”", speaker: "JBL G-125", about: "Custom-made “D” cabinet with a vintage JBL G-125", original: "1x12 JBG 125"),
        "2x10_vibrolux": .init(size: "2x10", cabinet: "Fender Vibrolux", speaker: "Fender Blue", about: "Late-’60s Fender Vibrolux with its stock vintage Fender “Blues”", original: "2x10 V-ux"),
        "2x12_silver_double": .init(size: "2x12", cabinet: "Fender Twin Reverb", speaker: "Jensen C12N", about: "Late-’60s Fender Twin Reverb with vintage Jensen C12Ns", original: "2x12 Two Verb"),
        "2x12_twin_JBLD120": .init(size: "2x12", cabinet: "Fender Twin Reverb", speaker: "JBL D-120F", about: "Late-’60s Fender Twin Reverb with vintage JBL D-120Fs", original: "2x12 JBF 120"),
        "2x12_black_8": .init(size: "2x12", cabinet: "Custom Altec", speaker: "Altec 8H Series II", about: "Custom Altec cabinet with vintage Altec 8H Series IIs", original: "2x12 Black 8H"),
        "2x12_ace_top": .init(size: "2x12", cabinet: "Vox AC30", speaker: "Celestion Silver", about: "Mid-’60s Vox AC30 with vintage Celestion “Silver Bulldogs”", original: "2x12 Ace Top"),
        "2x12_boutique_d65": .init(size: "2x12", cabinet: "Two-Rock", speaker: "Celestion G12-65", about: "Two-Rock extension cabinet with Celestion G12-65s", original: "2x12 Boutique D65"),
        "2x12_alnico_50": .init(size: "2x12", cabinet: "Fender Closed-back", speaker: "Eminence EJ1250", about: "Fender closed-back extension cabinet with Eminence EJ1250s", original: "2x12 Alnico 50"),
        "4x10_tweed_bman": .init(size: "4x10", cabinet: "Fender Bassman", speaker: "Jensen P10R", about: "’59 Fender Bassman with reissue Jensen P10Rs", original: "4x10 Bman"),
        // Which of the two is which: the factory preset "4x12 Green Punch" uses "mids", with the mics the manual lists for GB25 Punch.
        "4x12_vin_25_air": .init(size: "4x12", cabinet: "Marshall ’60s Thick", speaker: "Celestion Greenback", about: "Late-’60s Marshall with vintage 25-watt Celestion “Greenbacks”, fuller lows", original: "4x12 GB25 Thick"),
        "4x12_vin_25_mids": .init(size: "4x12", cabinet: "Marshall ’60s Punch", speaker: "Celestion Greenback", about: "Late-’60s Marshall with vintage 25-watt Celestion “Greenbacks”, tighter sound", original: "4x12 GB25 Punch"),
        "4x12_super_80": .init(size: "4x12", cabinet: "Marshall ’80s", speaker: "Celestion Classic Lead", about: "’80s Marshall with 80-watt Celestion Classic Leads", original: "4x12 Super 80"),
        "4x12_white_75": .init(size: "4x12", cabinet: "Marshall ’80s", speaker: "Celestion Creamback", about: "’80s Marshall with 75-watt Celestion Creambacks", original: "4x12 White 75"),
        "4x12_mar_GB30": .init(size: "4x12", cabinet: "Marshall “100” Birch", speaker: "Celestion Greenback 30", about: "Marshall “100” birch cabinet with 30-watt Celestion “Greenbacks”", original: "4x12 GB 30"),
        "4x12_mar_V30": .init(size: "4x12", cabinet: "Marshall 1960TV", speaker: "Celestion Vintage 30", about: "Marshall 1960TV with Celestion Vintage 30s", original: "4x12 UK VEE 30"),
        "4x12_mesa_V30": .init(size: "4x12", cabinet: "Mesa/Boogie Recto", speaker: "Celestion Vintage 30", about: "Mesa/Boogie Recto, large, with Celestion Vintage 30s", original: "4x12 CA VEE 30"),
    ]
    /// By the pedal's own option name.
    static let mics = ["Dynamic 421": "Sennheiser MD 421", "Dynamic 57": "Shure SM57", "Condenser 414": "AKG C414", "Ribbon 160": "Beyerdynamic M 160",
                       "Ribbon 121": "Royer R-121", "Condenser 67": "Neumann U 67", "direct": "Direct (DI)"]
    /// In the pedal's order.
    static let roomMics = ["Manley + U 67 (stereo)", "R84 + R-121 (stereo)", "Manley Reference", "Neumann U 67", "AEA R84", "Royer R-121"]

    static func cab(_ id: String) -> String { cabs[id].map { "\($0.size) \($0.cabinet) · \($0.speaker)" } ?? plain(id) }
    static func mic(_ id: String) -> String { mics[id] ?? plain(id) }
    /// For anything a later firmware adds.
    static func plain(_ id: String) -> String { id.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") }
}
