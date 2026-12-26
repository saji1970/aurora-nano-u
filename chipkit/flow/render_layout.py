# ChipKit: draw a layout picture for the dashboard.
#   klayout -zz -r render_layout.py -rd gds=chip.gds -rd out=layout.png -rd lyp=sg13g2.lyp
import pya

view = pya.LayoutView()
view.load_layout(gds, False)
view.load_layer_props(lyp)
view.set_config("background-color", "#000000")
view.set_config("grid-visible", "false")
view.set_config("text-visible", "false")
view.max_hier()
view.zoom_fit()
view.save_image(out, 1400, 1400)
print("wrote", out)
