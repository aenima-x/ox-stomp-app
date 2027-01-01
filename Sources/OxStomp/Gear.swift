/// The real equipment behind each of the pedal's models. Only names: the pedal is still addressed by its own ids and positions.
enum Gear {
    /// `original` is the name in Universal Audio's OX app. `sound` is our own summary of what that app says.
    struct Note { let original, about, sound: String }
    struct Cab {
        let size, cabinet, speaker, about, original, sound: String
        var note: Note { .init(original: original, about: about, sound: sound) }
    }
    /// By the pedal's id.
    static let cabs: [String: Cab] = [
        "1x10_black_cha": .init(size: "1x10", cabinet: "Fender Super Champ", speaker: "Fender Blue", about: "Fender Super Champ with a vintage Fender “Blue”", original: "1x10 Black Cha", sound: "Small and open-backed, with the honk of a small amp. Pushed hard, it adds low sub-octaves on high notes around F and B."),
        "1x12_tweed_jp12": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Jensen P12R", about: "’55 Fender Tweed Deluxe with a vintage Jensen P12R", original: "1x12 Blue J", sound: "Open back, with the American 12-inch sound of a well-worn speaker. Pushed hard, it breaks up on high notes around E, A, B and C♯."),
        "1x12_tweed_gb25": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Celestion Greenback", about: "’55 Fender Tweed Deluxe with a vintage Celestion “Greenback”", original: "1x12 GB 25", sound: "Open back, with a British speaker that takes overdrive better. Pushed hard, it breaks up on high notes around F and A."),
        "1x12_tweed_bluc15": .init(size: "1x12", cabinet: "Fender Tweed Deluxe", speaker: "Celestion Blue", about: "’55 Fender Tweed Deluxe with a reissue Celestion Alnico “Blue”", original: "1x12 Blu 15", sound: "Open back, with a low-power 15-watt speaker. Pushed hard, it breaks up on high notes around F, G♯ and C."),
        "1x12_black_lux": .init(size: "1x12", cabinet: "Fender Deluxe Reverb", speaker: "Oxford 12K5-6", about: "Mid-’60s Fender Deluxe Reverb with a vintage Oxford 12K5-6", original: "1x12 Black D-ux", sound: "Open back, a typical 12-inch combo with its speaker in good shape. Pushed hard, it breaks up on high notes around F, G♯ and C."),
        "1x12_black_gb30": .init(size: "1x12", cabinet: "Fender Princeton II", speaker: "Celestion G12H", about: "Fender Princeton II with a Celestion G12H", original: "1x12 Black GB 30", sound: "Open back, with a 30-watt British speaker that takes overdrive better. Pushed hard, it breaks up on high notes around E, G♯, B and C."),
        "1x12_redHK_JBLG125": .init(size: "1x12", cabinet: "Custom “D”", speaker: "JBL G-125", about: "Custom-made “D” cabinet with a vintage JBL G-125", original: "1x12 JBG 125", sound: "Articulate when clean, and warmer than the JBL D-120F. Pushed hard, it breaks up on high notes around C♯."),
        "2x10_vibrolux": .init(size: "2x10", cabinet: "Fender Vibrolux", speaker: "Fender Blue", about: "Late-’60s Fender Vibrolux with its stock vintage Fender “Blues”", original: "2x10 V-ux", sound: "Open back, a typical combo with two 10-inch speakers in good shape. Pushed hard, it breaks up on high notes around F."),
        "2x12_silver_double": .init(size: "2x12", cabinet: "Fender Twin Reverb", speaker: "Jensen C12N", about: "Late-’60s Fender Twin Reverb with vintage Jensen C12Ns", original: "2x12 Two Verb", sound: "Open back, with a lot of bottom and punch. Pushed hard, it breaks up on high notes around A and C♯."),
        "2x12_twin_JBLD120": .init(size: "2x12", cabinet: "Fender Twin Reverb", speaker: "JBL D-120F", about: "Late-’60s Fender Twin Reverb with vintage JBL D-120Fs", original: "2x12 JBF 120", sound: "Punchy and articulate, at its best with loud, clean tube amps. Pushed hard, it breaks up on high notes around D."),
        "2x12_black_8": .init(size: "2x12", cabinet: "Custom Altec", speaker: "Altec 8H Series II", about: "Custom Altec cabinet with vintage Altec 8H Series IIs", original: "2x12 Black 8H", sound: "Half-closed back and high-power speakers that cut through a mix. Pushed hard, it breaks up on high notes around F♯ and G."),
        "2x12_ace_top": .init(size: "2x12", cabinet: "Vox AC30", speaker: "Celestion Silver", about: "Mid-’60s Vox AC30 with vintage Celestion “Silver Bulldogs”", original: "2x12 Ace Top", sound: "Open back, a British 12-inch combo with well-used speakers. Pushed hard, it breaks up on high notes around G♯ and C."),
        "2x12_boutique_d65": .init(size: "2x12", cabinet: "Two-Rock", speaker: "Celestion G12-65", about: "Two-Rock extension cabinet with Celestion G12-65s", original: "2x12 Boutique D65", sound: "Ported, with tight and clear lows, for blues and rock. Pushed hard, it breaks up on high notes around F♯ and C♯."),
        "2x12_alnico_50": .init(size: "2x12", cabinet: "Fender Closed-back", speaker: "Eminence EJ1250", about: "Fender closed-back extension cabinet with Eminence EJ1250s", original: "2x12 Alnico 50", sound: "Closed back, for smooth single notes with high gain. Pushed hard, it breaks up on high notes around F♯, A♯, B and C♯."),
        "4x10_tweed_bman": .init(size: "4x10", cabinet: "Fender Bassman", speaker: "Jensen P10R", about: "’59 Fender Bassman with reissue Jensen P10Rs", original: "4x10 Bman", sound: "Open back, made for bass. Scooped mids and extra presence. Pushed hard, it breaks up on high notes around C."),
        // Which of the two is which: the factory preset "4x12 Green Punch" uses "mids", with the mics the manual lists for GB25 Punch.
        "4x12_vin_25_air": .init(size: "4x12", cabinet: "Marshall ’60s Thick", speaker: "Celestion Greenback", about: "Late-’60s Marshall with vintage 25-watt Celestion “Greenbacks”, fuller lows", original: "4x12 GB 25 Thick", sound: "Closed back, a classic for rock, with more bass and low mids. Pushed hard, it breaks up on high notes around F♯, G♯ and C."),
        "4x12_vin_25_mids": .init(size: "4x12", cabinet: "Marshall ’60s Punch", speaker: "Celestion Greenback", about: "Late-’60s Marshall with vintage 25-watt Celestion “Greenbacks”, tighter sound", original: "4x12 GB 25 Punch", sound: "Closed back, a classic for rock, with slightly scooped mids. Pushed hard, it breaks up on high notes around F♯, G♯ and C."),
        "4x12_super_80": .init(size: "4x12", cabinet: "Marshall ’80s", speaker: "Celestion Classic Lead", about: "’80s Marshall with 80-watt Celestion Classic Leads", original: "4x12 Super 80", sound: "Ported, with soft highs. Pushed hard, it breaks up on high notes around F, A♯ and C♯."),
        "4x12_white_75": .init(size: "4x12", cabinet: "Marshall ’80s", speaker: "Celestion Creamback", about: "’80s Marshall with 75-watt Celestion Creambacks", original: "4x12 White 75", sound: "Ported, with extended highs. Pushed hard, it breaks up on high notes around G♯ and C♯."),
        "4x12_mar_GB30": .init(size: "4x12", cabinet: "Marshall “100” Birch", speaker: "Celestion Greenback 30", about: "Marshall “100” birch cabinet with 30-watt Celestion “Greenbacks”", original: "4x12 GB 30", sound: "Closed back, with clear highs and tight bass, for distorted classic rock. Pushed hard, it breaks up on high notes around D."),
        "4x12_mar_V30": .init(size: "4x12", cabinet: "Marshall 1960TV", speaker: "Celestion Vintage 30", about: "Marshall 1960TV with Celestion Vintage 30s", original: "4x12 UK VEE 30", sound: "Closed back, with an aggressive edge in the upper mids, for modern rock and metal. Pushed hard, it breaks up on high notes around C."),
        "4x12_mesa_V30": .init(size: "4x12", cabinet: "Mesa/Boogie Recto", speaker: "Celestion Vintage 30", about: "Mesa/Boogie Recto, large, with Celestion Vintage 30s", original: "4x12 CA VEE 30", sound: "Deep closed back, with strong low mids and an edge on top, for heavy, scooped amps. Pushed hard, it breaks up on high notes around D."),
    ]
    /// By the pedal's own option name.
    static let mics = ["Dynamic 421": "Sennheiser MD 421", "Dynamic 57": "Shure SM57", "Condenser 414": "AKG C414", "Ribbon 160": "Beyerdynamic M 160",
                       "Ribbon 121": "Royer R-121", "Condenser 67": "Neumann U 67", "direct": "Direct (DI)"]
    /// In the pedal's order.
    static let roomMics = ["Manley + U 67 (stereo)", "R84 + R-121 (stereo)", "Manley Reference", "Neumann U 67", "AEA R84", "Royer R-121"]
    /// By the pedal's own option name.
    static let micNotes: [String: Note] = [
        "Dynamic 421": .init(original: "Dynamic 421", about: "Sennheiser MD 421", sound: "Fuller lows and smoother highs than the SM57, for smooth distorted tones. Modelled on a white one from 1963."),
        "Dynamic 57": .init(original: "Dynamic 57", about: "Shure SM57", sound: "The usual choice for loud guitar amps. Rolled-off lows and forward upper mids, so it cuts through a mix."),
        "Condenser 414": .init(original: "Condenser 414", about: "AKG C414", sound: "Clear highs and punchy lows, a modern “smile” curve. Some speakers may need the low cut."),
        "Ribbon 160": .init(original: "Ribbon 160", about: "Beyerdynamic M 160", sound: "Smooth mids and warm highs, as on late-’60s English rock records. Modelled on a silver one from the ’60s."),
        "Ribbon 121": .init(original: "Ribbon 121", about: "Royer R-121", sound: "Silky highs and deep lows. Often paired with the SM57, and good by itself. Some speakers may need the low cut."),
        "Condenser 67": .init(original: "Condenser 67", about: "Neumann U 67", sound: "A wide range without harsh highs or heavy lows, and a gentle lift in the upper mids for distorted rhythm."),
        "direct": .init(original: "Direct", about: "Direct box (DI)", sound: "Only the amp: no speaker and no microphone."),
    ]
    /// In the pedal's order.
    static let roomNotes: [Note] = [
        .init(original: "Condenser Stereo", about: "Manley + U 67, a stereo pair", sound: "By the drums, with clear highs and thick lows. DAMP tightens the lows and makes the room quicker."),
        .init(original: "Ribbon Stereo", about: "R84 + R-121, a stereo pair", sound: "By the drums, warm and vintage. DAMP takes out mids and makes the room quicker."),
        .init(original: "Condenser Man Mono", about: "Manley Reference", sound: "On the left of the room, with punchy mids and thick lows. DAMP tightens the lows and tames the mids."),
        .init(original: "Condenser 67 Mono", about: "Neumann U 67", sound: "On the right of the room, near the drums, with smooth mids and strong lows. DAMP takes out the deepest lows."),
        .init(original: "Ribbon 84 Mono", about: "AEA R84", sound: "An old studio sound, dark and centred on the mids. DAMP takes out mids, adds some highs and makes the room quicker."),
        .init(original: "Ribbon 121 Mono", about: "Royer R-121", sound: "Depth and punch that stay out of the way of the close mics’ highs. DAMP tightens the lows and makes the room quicker."),
    ]

    static func cab(_ id: String) -> String { cabs[id].map { "\($0.size) \($0.cabinet) · \($0.speaker)" } ?? plain(id) }
    static func mic(_ id: String) -> String { mics[id] ?? plain(id) }
    /// For anything a later firmware adds.
    static func plain(_ id: String) -> String { id.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") }
}
