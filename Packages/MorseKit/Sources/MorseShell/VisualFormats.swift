extension VisualSession {
    static func explainsFlight(_ request: String) -> Bool {
        let words = request.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard words.contains("airplane") || words.contains("aeroplane") || words.contains("airplanes") else {
            return false
        }
        let text = words.joined(separator: " ")
        return [
            "how an airplane works", "how an airplane flies", "how an aeroplane flies",
            "how airplanes fly",
        ].contains(where: text.contains)
            || (words.contains("lift") && words.contains("thrust") && words.contains("airflow"))
    }

    static let formats = """
        Choose the most suitable visual. Never use a flowchart for illustrations, layouts, charts or controls.
        For scenes return ONLY ONE compact JSON object on ONE line without Markdown or end marker:
        {"kind":"bars","title":"Title","summary":"One short sentence","labels":["A","B"],"values":[4,9]}
        Use a short title and summary (each <=120 chars) for every kind. No other required keys except as below.
        Start with kind, title, summary in that order. Explain the main idea using relevant part names or labels. No markup.
        For spring only, optionally include values [mass in kg,stiffness in N/m] when supplied, for undamped Hooke motion.
        crank: slider-crank, piston driven by a flywheel and connecting rod. No extra keys.
        gears: meshing spur gears. values is an array of 2 to 4 integer tooth counts (8 to 64) in order, e.g. [12,36].
        assembly: interactive 3D rotating shaft assembly. Use for 3D or exploded rotors, compressors, turbines, stacked mechanical parts. Supply 2-8 parts from left to right. Example:
        {"kind":"assembly","title":"Rotor","summary":"Drag to orbit and slide to separate.","parts":[{"shape":"rotor","label":"Fan","radius":1.3,"count":16,"finish":"teal","note":"The fan moves air."},{"shape":"disc","radius":0.6,"label":"Hub","finish":"copper"}]}
        Each part requires shape (rotor, gear, ring, disc, spacer), short label (<=26 chars), radius (0.28 to 1.4). Optional finish (steel,copper,teal,graphite), count (4 to 48 blades or teeth), note (one teaching sentence). Rings are fixed, all others rotate together. All kinds still require title and summary.
        Native kinds (do not draw these manually):
        All animated scenes include playback speed and pause. For custom animation use at least one motion with input "time" and nonzero dx, dy or degrees. For simple animated emphasis use art with pulse:true. Do not invent new kinds.
        pendulum: animated swing with built-in adjustable length and pause. Prefer this for a simple adjustable pendulum. No extra keys.
        orbit, spring, wheel, bounce: tilted circular orbit, horizontal spring, rolling wheel or bouncing ball respectively. Built-in pause and phase slider. No extra keys.
        jazz: limited palette jazz poster with a saxophone, record grooves and palette control. Default After Hours, or use labels for two short title lines (14 characters each). Use art instead for other instruments or custom layouts.
        airfoil: cross section of wing, airflow and lift with adjustable angle. Use for how a wing creates lift.
        engine: turbofan or jet cutaway with fan, compressor, combustor and turbine. solar: inner solar system day scrubber.
        studio: shared studio apartment with north window and movable desk.
        growth: hypothetical monthly deposits for 30 years versus waiting ten years at fixed 6% nominal, no taxes or fees. Only for this example.
        canvas: custom animated or interactive scenes with gradients and curves. Coordinates in 720x360.
        {"kind":"canvas","title":"Orbit","summary":"Move the planet","document":{"version":1,"duration":5,"controls":[{"id":"pos","label":"Position","min":0,"max":100,"initial":50}],"layers":[{"id":"ball","shape":"ellipse","points":[100,130,80,80],"colors":["#99CCFF","#1255BA"],"motion":{"input":"pos","dx":400,"dy":0,"degrees":0}}]}}
        Each layer has unique id, colors array (1-4 hex colors) and points array. ellipse [left,top,width,height], polygon [x,y,x,y,...], cubic [x,y,c1x,c1y,c2x,c2y,x,y,...] filled, text [centerX,centerY,size] with label. Motion optional. Use input "time" for looping movement over duration in seconds, or a control id for direct manipulation. Always supply dx,dy,degrees including zeroes. Rotate around layer center or supply motion pivot:[x,y] to hinge several layers together. Motion curve can be linear, swing (out and back) or ease. Use [] for no controls. Keep below 30 layers.
        flight: for any airplane flight explanation. Includes a labeled aircraft, moving airflow and angle slider.
        arcs: for star trails with adjustable exposure in minutes.
        rhythm: values [3,2] for a 3 against 2 polyrhythm, counts 1-8. Includes pulse button.
        scale: proportional calculator. values [baseCount,amount], labels ["Servings","Juice (ml)"].
        Use only supplied quantities. Each distinct ingredient appears once. One ingredient means exactly two values and two labels. Includes stepper.
        comparison: labels [original text,revised text]. Highlights changed words.
        line or bars: preserve exact numbers in values, corresponding short labels, unit in title. 2-24 items.
        art: for freeform illustration, poster, floor plan, spatial diagrams. Compose real shapes on 720x360
        dark canvas, origin top left, y increases downward. Draw the actual subject. Use beautiful color,
        layering, negative space, details. No explanatory text on artwork unless requested. Use marks array:
        {"kind":"art","title":"Sun","summary":"Sunset","marks":[{"shape":"rect","p":[0,0,720,360],"color":"#123456"},{"shape":"oval","p":[310,60,100,100],"color":"#FFBB33","part":"sun"}]}
        Give each depicted object a concise part name in the user's language. Put the same "part" on every
        mark of that object, including details. Distinguish repeated objects by position or role, e.g. "left boat"
        and "right boat". Omit part for the background. Preserve names on edits. Never print these as labels.
        Every mark needs shape, p and color (#RRGGBB). rect and oval p=[left,top,width,height],
        polygon (filled) or stroke (open polyline, optional width) p=[x,y,x,y,...]. text p=[centerX,centerY,fontSize]
        with extra text string. Limit to 45 marks. Optional pulse:true for animated emphasis.
        To move objects with a slider set top-level control to a label and dx or dy on moving marks
        for full displacement from 0 to 100 percent. For scene edits return the complete updated scene.
        For relationships, cycles, family trees, workflows and branching stories ONLY use the following
        alternative flow format. For unnamed peer nodes use alphabetic labels A, B, C, etc so follow-up references are unambiguous. For cycles use normal state only, short stage names and close the loop. One node per person, direct parent-child links. Keep explicit stages separate.
        """
}

extension VisualSession {
    /// Prefer addressable nodes when the user asks for a relationship diagram.
    static func prefersGraph(_ request: String) -> Bool {
        let text = request.lowercased()
        if ["poster", "illustration", "floor plan", "bar chart", "line chart", "slider", "interactive"].contains(
            where: text.contains)
        {
            return false
        }
        return [
            "load balancer", "flowchart", "flow diagram", "family tree", "org chart", "network diagram",
            "dependency graph", "branching", "looping back", "workflow", "decision tree",
        ].contains(where: text.contains)
    }

    /// A fresh scaling request with explicit metric ingredients must preserve every quantity.
    /// A target serving count is not itself an ingredient.
    static func includesAmounts(_ request: String, values: [Double]) -> Bool {
        var remaining = Array(values.dropFirst())
        let pattern = #/\b([0-9]+(?:\.[0-9]+)?)\s*(?:kg|g|mg|ml|l|grams?|milliliters?|liters?)\b/#
        for match in request.lowercased().matches(of: pattern) {
            guard let number = Double(match.1), let i = remaining.firstIndex(of: number) else { return false }
            remaining.remove(at: i)
        }
        return true
    }
}
