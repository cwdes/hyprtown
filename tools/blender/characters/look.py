"""Render-only touches for the Blender previews and sheet, so they show what the game shows: the vertex colour
(baked occlusion, panel lines, wear) multiplied into every surface but the lights, as scripts/characters/nordic.gd
does in Godot. Never used by build.py: the exported materials stay plain PBR."""

LIGHTS = ("Seam", "SeamGlow")
# The ceramic's clear coat (amount, roughness): the same numbers as scripts/characters/nordic.gd.
COAT = (0.1, 0.6)


def game_shading(objects):
    """Multiply the mesh's colour attribute into the base colour of each of its materials (once per material)."""
    done = set()
    for ob in objects:
        if ob.type != "MESH" or not ob.data.color_attributes:
            continue
        attribute = ob.data.color_attributes[0].name
        for slot in ob.material_slots:
            mat = slot.material
            if mat is None or mat.name in done or mat.name.split(".")[0] in LIGHTS or not mat.use_nodes:
                continue
            done.add(mat.name)
            nodes = mat.node_tree.nodes
            links = mat.node_tree.links
            bsdf = nodes.get("Principled BSDF")
            if bsdf is None:
                continue
            colour = nodes.new("ShaderNodeVertexColor")
            colour.layer_name = attribute
            multiply = nodes.new("ShaderNodeMix")
            multiply.data_type = "RGBA"
            multiply.blend_type = "MULTIPLY"
            multiply.inputs["Factor"].default_value = 1.0
            base = bsdf.inputs["Base Color"]
            if base.is_linked:
                links.new(base.links[0].from_socket, multiply.inputs["A"])
            else:
                multiply.inputs["A"].default_value = base.default_value
            links.new(colour.outputs["Color"], multiply.inputs["B"])
            links.new(multiply.outputs["Result"], base)
            if mat.name.split(".")[0] == "Ceramic":
                # The satin glaze's thin, soft clear coat, as the game adds it.
                bsdf.inputs["Coat Weight"].default_value = COAT[0]
                bsdf.inputs["Coat Roughness"].default_value = COAT[1]
