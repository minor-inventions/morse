import Foundation

/// Give the model art direction, leaving the geometry and behavior to the program.
enum SpatialDirection {
    static func brief(for request: String) -> String {
        let text = request.lowercased()
        func has(_ terms: [String]) -> Bool { terms.contains(where: text.contains) }
        let study: String
        if has(["wind turbine", "windmill"]) && !has(["cutaway", "exploded"]) {
            study = """
                Layer two distant misty slopes behind the ridge. Light the nacelle and long ivory blades
                against a deeper blue sky. Include contrasting blade tip stripes to reveal the motion.
                Landscape study. Frame the full tower and rotor against an open sky from slightly off-axis.
                Use Y up. Tower along Y, rotor in XY, rotation around Z, camera on +Z with slight X offset.
                Use DoubleSide for blade surfaces. Keep hub on tower and tower planted on solid terrain.
                Rotate three long tapered blades about the hub, with clear separation from the tower.
                Keep terrain below the blade sweep. Use wind speed to drive visible rotation. For callouts
                attach separate stationary anchors, never reposition the actual geometry to place a label.
                """
        } else if has(["piston", "slider crank", "slider-crank", "connecting rod"]) {
            study = """
                Slider-crank. Look down the crankshaft, with a slight side reveal. Cut away the near cylinder wall.
                For this scene use function build(THREE,scene,camera,sliderCrank). Make three sibling Groups at origin:
                crank with pin at local (0,r,0), upright rod centered on origin with ends at y=±L/2,
                piston centered at its wrist. Use r>0 and L>2r. During build call
                const drive=sliderCrank(crank,rod,piston,r,L); then call drive(angleRadians) in update.
                This applies the exact slider-crank solution (rise=sqrt(L*L-x*x)) and adds both pairs
                of userData.joint markers. Do not add your own markers or transform those groups yourself.
                Use only narrow side rails as cylinder walls, leaving
                the crank and rod exposed. Move piston, rings and wrist pin together.
                """
        } else if has(["cutaway", "engine", "turbine", "compressor", "exploded", "motor"]) {
            study = """
                Technical cutaway. Build each blade row radially. For shaft along X, use N pivots at
                the shaft center rotated about X by i*2π/N with one blade offset along each pivot's
                local Y. Rotating blades individually in place leaves them stacked. Use swept blades
                and a contrasting inlet cone. Make hot combustion an emissive annulus with gold flame tips.
                Fan and rotor blade tips should reach 95% of the inner casing radius.
                Use a long horizontal axis (length 3 to 3.5 times diameter) and a mostly
                broadside camera looking slightly into the inlet. Show every stage simultaneously.
                Use a continuous satin half-shell with at most two end rims, never a row of wire hoops. Use
                material.side=THREE.BackSide so ONLY the rear wall is visible. No opaque inner sleeves,
                outer tubes or caps in front of moving parts. Keep combustion and moving airflow fully visible.
                Distinguish blades, hubs, shaft and housings with machined bevels, fine rims and dark gaps.
                Group moving parts at real pivots. If flow matters, run luminous tapered traces through the actual stages,
                cool upstream and gold downstream. Anchor 3 or 4 short component labels along the axis.
                """
        } else if has(["clock", "gear", "linkage", "piston", "mechanism"]) {
            study = """
                Mechanical study. Use a near frontal, slightly elevated product view and an open frame.
                Make polished brass edges catch the key against blued steel recesses. Show pivots, spokes and teeth.
                Keep connected parts in contact, align pitch circles and drive rotations from one consistent phase.
                External gears share a tooth pitch. Space centers by the sum of pitch radii. Offset a tooth
                against a gap, then counter-rotate the follower by the driver angle times -Ndriver/Nfollower.
                For an external spur pair prefer function build(T,s,c,sliderCrank,K) and
                const {a,b,drive}=K.gearPair(parent,24,36,.1,.22,K.finish("brass"),K.finish("steel")).
                Tooth counts 18–64, module, depth, materials. Returns two complete spoked meshes in XY at
                x=-radiusB,+radiusA. Radius = module*teeth/2. Label the meshes, add index marks to them,
                position the parent, and call drive(driverRadians) in update. Do not re-space the pair.
                Increasing driver radians turn counterclockwise from +Z. Explain opposite directions and
                the tooth ratio instead of claiming a fixed clockwise direction when the camera can orbit.
                Leave space for the entire sweep of moving parts. Include an asymmetric motion cue.
                Clocks need a readable dial with hour ticks and hands, open spoked gears with holes, a continuous
                pendulum from pivot to bob. Layout clocks horizontally with a large ivory dial at left, gears
                at right. Use CircleGeometry facing +Z for the dial, hands just in front. Keep rails behind.
                """
        } else if has(["galaxy", "black hole", "accretion", "eclipse", "solar", "planet", "orbital"]) {
            let bodies =
                has(["solar system", "earth and moon", "eclipse"])
                ? """
                Use a luminous amber Sun with additive halos, blue oceans, raised green continents,
                a silver Moon, distinct thin orbit paths and a sparse field of tiny stars.
                """ : ""
            study = """
                For orbit models place the primary body at the orbit center. View from slightly above the
                XZ plane. Frame the entire outer orbit including satellite offsets at maximum distance.
                \(bodies)
                Exaggerate body sizes for readability. Attach labels to translating bodies.
                Astronomical illustration. Compose a legible diagonal in deep ink space, with restrained distant stars.
                Keep the primary body large and the secondary silhouettes distinct. Convey depth with occlusion,
                a thin illuminated limb and layered additive halos with depthWrite false. Preserve deep shadows.
                For a disk use many fine varied streaks with radial color falloff, an incandescent inner rim and
                differential rotation. For an eclipse show alignment and the actual shadow direction.
                """
        } else if has(["dna", "double helix"]) {
            study = """
                Molecular study. Build the helix along world X, camera near +Z. Rotate around X for motion.
                Tilt the whole structure just 10 degrees in the image plane. Keep the full length visible
                across the wide frame. Use contrasting jewel-toned strands and tapered rungs.
                Show two thick continuous contrasting strands exactly half a turn apart, connected by
                two-tone rungs. Limit to about two turns. Leave space between rungs.
                Use continuous smooth backbones, contrasting paired units and precise endpoints. Preserve connections
                through the full slider range. Prefer a few disciplined colors, satin highlights and clear negative space.
                """
        } else if has(["brass rings", "nested rings"]) {
            study = """
                Jewelry photography. Fill the frame with finely edged luminous hoops around a contrasting
                jewel core on a slender support. Aim one label at a different point on each rim.
                Vary brass and champagne tones. Use a cool specular accent and asymmetrical motion cues.
                """
        } else if has(["city", "train", "architecture", "building", "landscape"]) {
            study = """
                Architectural miniature. Compose a layered three-quarter view with a clear foreground route,
                varied silhouettes, distant haze, and a dominant landmark. Use instanced details and pools of light.
                Carry windows around visible facades. Give the moving subject a bright roofline and visible path.
                If the user asks to orbit, set scene.userData.orbit=true. The host then orbits the camera
                around the origin using u. Keep the camera fixed and animate trains with t alone.
                This is a diorama. Omit stage narration and labels unless requested. Keep the train in the
                foreground on an unobstructed route outside buildings. Use simple box rails or a smooth path
                with TubeGeometry(path,64,.04,6,false). Keep windows under 800 instances.
                """
        } else {
            study =
                "Choose a distinctive viewpoint that exposes the most important relationship and its changing state."
        }
        return """
            Art direction. Follow the user's explicit style and camera preferences first.
            Plan the silhouette, moving assemblies, shared pivots, lighting and label space before coding.
            Include trim and moving children in the selectable parent Group. For explanatory models and
            kinetic sculptures use 2–4 stages unless unwanted. For articulated pins, put an empty Object3D
            on each connected body at the shared pivot. Give both the same userData.joint string, unique
            per pin. Omit markers for exploded views and gear teeth.
            \(study)
            Compose for a wide 2:1 exhibit. Aim for 78–88% of the limiting dimension with breathing room throughout.
            For a cinematic product reveal or kinetic sculpture with a fixed camera, set
            scene.userData.cameraArc=true for a subtle six-second camera sweep. Skip it for a fixed-view
            request, diagrams requiring alignment, orbit controls or your own moving camera.
            Use a stable camera, or a gentle motivated move. Make motion readable over six seconds, never frame-dependent.
            For manufactured parts use a narrow bevel, contrasting fasteners and a fine edge catch.
            Optional fifth build argument K offers K.finish("steel"|"brass"|"enamel"|"graphite",optionalHex).
            Choose a dominant material, a supporting neutral and one highlight color. Avoid muddy black metals.
            For a studio light rig set scene.userData.studio=true instead of adding lights. It provides a warm key,
            cool fill, reflected softboxes, bright rear edge and hemisphere. Use metalness .35–.65 and roughness .25–.5 with it.
            You may instead design your own lights. For concise diagram callouts assign object.userData.label="Fan"
            on up to four actual part centers. The renderer projects and typesets them. Avoid text in art scenes.
            Match the slider to the exact requested action. No unrelated speed controls.
            Set scene.userData.autoFit=false only if deliberately composing an extreme close-up or wide shot.
            Build geometry once. Never add meshes or accumulate transforms in the update callback.
            For a glow control vary luminous area as well as intensity so bright materials remain interactive.
            Use a precise short title and a summary explaining what changes when the control moves.
            """
    }
}
