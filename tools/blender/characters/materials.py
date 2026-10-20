"""Materials of the Nordic cast (Principled BSDF, exported as glTF PBR).

Names are part of the contract: the game finds the seam by its material name, `Seam` (scripts/contractor.gd
`seam()`). Everything else is plain PBR the importer turns into
StandardMaterial3D: matte white ceramic, soft dark technical fabric, graphite mechanics, charcoal wool,
waxed canvas, oilskin, leather.
"""

SPECS = {
    # name: base colour (linear), roughness, metallic, extras
    # Satin, not glossy: the game adds a thin, soft clear coat (scripts/characters/nordic.gd).
    "Ceramic": ((0.64, 0.63, 0.6), 0.58, 0.0, {}),
    "Joint": ((0.030, 0.031, 0.034), 0.72, 0.0, {}),
    "Mechanism": ((0.085, 0.086, 0.09), 0.36, 0.85, {}),
    "Wool": ((0.03, 0.03, 0.033), 0.95, 0.0, {}),
    "Canvas": ((0.13, 0.1, 0.068), 0.93, 0.0, {}),
    "Oilskin": ((0.034, 0.038, 0.032), 0.58, 0.0, {}),
    "Leather": ((0.085, 0.05, 0.028), 0.6, 0.0, {}),
    "Steel": ((0.5, 0.5, 0.5), 0.35, 1.0, {}),
    # Old brass: Genesis' sun disc, the Analyst's spectacles, the Mason's square and compasses, the Mailman's horn.
    # Warm and a little dull, never chrome.
    "Brass": ((0.5, 0.36, 0.15), 0.4, 1.0, {}),
    # Sealing wax and red thread: the Mailman's seal, the Analyst's pins and string.
    "Wax": ((0.32, 0.03, 0.024), 0.42, 0.0, {}),
    # Wool felt: a deep ink slate, a shade off the charcoal of Genesis' coat (a council hat's band).
    "Felt": ((0.02, 0.029, 0.034), 0.93, 0.0, {}),
    # The owner's knit: warm charcoal, ribbed.
    "Knit": ((0.05, 0.047, 0.045), 0.96, 0.0, {}),
    # The council's figures (DECISIONS 195, era_attire.py): undyed linen and cream wool, Aristotle's ochre, a darker
    # linen; the frock coats' black broadcloth, Union-blue serge and charcoal worsted; a dove waistcoat; black felt and
    # silk hats; horn buttons; the moustache's hair; the lenses' fleece, jersey, white shirt and charcoal suit.
    "Linen": ((0.62, 0.58, 0.47), 0.82, 0.0, {}),
    "LinenDark": ((0.17, 0.14, 0.1), 0.85, 0.0, {}),
    "Cream": ((0.6, 0.55, 0.44), 0.93, 0.0, {}),
    "Ochre": ((0.4, 0.24, 0.09), 0.93, 0.0, {}),
    "Broadcloth": ((0.024, 0.023, 0.023), 0.78, 0.0, {}),
    "Serge": ((0.035, 0.055, 0.14), 0.9, 0.0, {}),
    "Worsted": ((0.055, 0.055, 0.06), 0.86, 0.0, {}),
    "Dove": ((0.42, 0.4, 0.36), 0.86, 0.0, {}),
    "FeltBlack": ((0.018, 0.018, 0.018), 0.95, 0.0, {}),
    "Silk": ((0.014, 0.014, 0.015), 0.32, 0.0, {}),
    "Horn": ((0.07, 0.05, 0.035), 0.5, 0.0, {}),
    "Hair": ((0.08, 0.055, 0.035), 0.9, 0.0, {}),
    "Navy": ((0.03, 0.045, 0.1), 0.85, 0.0, {}),
    "Fleece": ((0.045, 0.085, 0.07), 0.95, 0.0, {}),
    "Jersey": ((0.05, 0.06, 0.09), 0.95, 0.0, {}),
    "Shirt": ((0.8, 0.8, 0.78), 0.72, 0.0, {}),
    "Suit": ((0.034, 0.034, 0.038), 0.86, 0.0, {}),
}

# The seam's default colour and strength per character; the game changes the colour per contractor: every agent wears
# its record's accent (data/world_seed.json), the seam in its saturated form (DECISIONS 264). The named agents' here
# are those forms, for the Blender sheet; the plain figure's (townsfolk) is a dim grey.
SEAMS = {
    "genesis": ((1.0, 0.82, 0.2), 5.0),        # pale gold (b8a45e)
    "builder": ((1.0, 0.45, 0.1), 5.0),        # deep amber (7e4521)
    "correspondent": ((0.19, 0.56, 1.0), 5.0),  # post blue (375273)
    "townsfolk": ((0.55, 0.57, 0.6), 1.2),      # dim grey
    "analyst": ((1.0, 0.18, 0.14), 5.0),        # red (702b28)
    "owner": ((0.27, 0.73, 1.0), 5.0),          # your own deepened glacier blue (688499; scripts/seating/seating.gd)
    # The council's figures (DECISIONS 195): their accents from data/council/members.json (the game sets them).
    "plato": ((0.44, 0.56, 0.69), 4.0), "aristotle": ((0.54, 0.6, 0.36), 4.0), "nietzsche": ((0.61, 0.31, 0.42), 4.0),
    "grant": ((0.31, 0.39, 0.46), 4.0), "rockefeller": ((0.7, 0.61, 0.35), 4.0), "contrarian": ((0.2, 0.27, 0.35), 4.0),
    "deployer": ((0.36, 0.5, 0.42), 4.0), "toolmaker": ((0.69, 0.34, 0.25), 4.0),
}


def principled(bpy, name, base, roughness, metallic, extras):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "sheen" in extras:
        bsdf.inputs["Sheen Weight"].default_value = extras["sheen"]
    if "alpha" in extras:
        bsdf.inputs["Alpha"].default_value = extras["alpha"]
        mat.surface_render_method = "BLENDED"
    if "emission" in extras:
        colour, strength = extras["emission"]
        bsdf.inputs["Emission Color"].default_value = (*colour, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    # Every surface is closed or has a back of its own (cloth has an inner face): cull back faces.
    mat.use_backface_culling = True
    mat.diffuse_color = (*base, 1.0)
    return mat


def accent(parent):
    """`Accent`: the trim that carries the agent's colour on its clothes (DECISIONS 262), a copy of the garment's own
    cloth (`parent`), which the game dyes; by name, like `Seam`, it is part of the contract."""
    mat = parent.copy()
    mat.name = "Accent"
    return mat


def build(bpy, seam_colour, seam_strength):
    mats = {}
    for name, (base, rough, metal, extras) in SPECS.items():
        mats[name] = principled(bpy, name, base, rough, metal, extras)
    mats["Seam"] = principled(bpy, "Seam", seam_colour, 0.3, 0.0, {"emission": (seam_colour, seam_strength)})
    # The seam's glow on the glaze (body.py seam_film): clear here; the game draws it in the agent's colour.
    mats["SeamGlow"] = principled(bpy, "SeamGlow", seam_colour, 1.0, 0.0, {"alpha": 0.0})
    return mats
