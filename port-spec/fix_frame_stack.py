from pathlib import Path
p = Path(r"entry/src/main/ets/tabs/FloorplanTab.ets")
t = p.read_text(encoding="utf-8")

# 1. The frame Stack must have the canvas' exact size, so overlay coordinates
#    (the details popup) are frame-relative; centre it in the plate.
t = t.replace("""          } else {
            Stack() {
              Canvas(this.ctx)""", """          } else {
            Column() {
              Stack() {
              Canvas(this.ctx)""", 1)
t = t.replace("""              .onDisappear: () => {
                this.enlargedKey = '';
              },
            })""", """              .onDisappear: () => {
                this.enlargedKey = '';
              },
            })""")
# close the new Column after the frame stack; find the end of the frame Stack by
# the hint builders that follow it
t = t.replace("""              if (this.placing) {
                this.hintPill('Click where the access point is. Esc cancels.')
              } else if (!Measurement.running && this.pointCount() < ENOUGH_POINTS) {
                this.nextStepHint()
              }
            }
            .width('100%')
            .alignContent(Alignment.Center)
          }""", """              if (this.placing) {
                this.hintPill('Click where the access point is. Esc cancels.')
              } else if (!Measurement.running && this.pointCount() < ENOUGH_POINTS) {
                this.nextStepHint()
              }
              }
              .width(this.frameW)
              .height(this.frameH)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          }""", 1)
# 2. the popup is frame-relative now: drop the plate padding offset
t = t.replace("""    // the canvas sits inside the plate's 20px padding
    return { x: left + 20, y: top + 20 };""", """    return { x: left, y: top };""")
p.write_text(t, encoding="utf-8")
print("ok")
