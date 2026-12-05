import type { DdlItem } from '../../services/deadline/DdlModels';
import { computeDdlRemainRatio } from '../../services/deadline/DdlModels';
import { buildDdlCardTextLines, getDdlCardLayoutSpec } from './ddlListModel';
import type { DdlCardLayoutSpec, DdlCardTextLines } from './ddlListModel';

@Component
export struct DdlCard {
  @Prop event: DdlItem;
  @Prop warningDays: number = 7;
  @Prop nowMs: number = 0;

  onTap: () => void = () => {};
  onDoneChange: (checked: boolean) => void = () => {};

  private baseFont: number = 12;

  private urgencyOpacity(): number {
    const deadline = this.event.endTime > 0 ? this.event.endTime : this.event.startTime;
    const now = this.nowMs > 0 ? this.nowMs : Date.now();
    return 1 - computeDdlRemainRatio(deadline, now, this.warningDays);
  }

  @Builder
  private CardBackground() {
    Stack() {
      Row() {}.width('100%').height('100%')
        .backgroundColor(this.event.done ? $r('app.color.ddl_done') : $r('app.color.ddl_normal'))
      if (!this.event.done) {
        Row() {}.width('100%').height('100%')
          .backgroundColor($r('app.color.ddl_urgent')).opacity(this.urgencyOpacity())
      }
    }.width('100%').height('100%').borderRadius(8).clip(true)
  }

  private lines(): DdlCardTextLines {
    const now = this.nowMs > 0 ? this.nowMs : Date.now();
    return buildDdlCardTextLines(this.event, now);
  }

  private layoutSpec(): DdlCardLayoutSpec {
    return getDdlCardLayoutSpec();
  }

  build() {
    Row() {
      Column() {
        Text(this.lines().title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))

        if (this.lines().body.length > 0) {
          Text(this.lines().body)
            .fontSize(this.baseFont)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .textAlign(TextAlign.Start)
        }

        Text(this.lines().remain)
          .fontSize(this.baseFont)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .margin({ top: 5 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      .layoutWeight(1)

      Toggle({ type: ToggleType.Checkbox, isOn: this.event.done })
        .onChange((checked: boolean) => {
          this.onDoneChange(checked);
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      top: this.layoutSpec().contentVerticalPaddingVp,
      bottom: this.layoutSpec().contentVerticalPaddingVp,
      left: this.layoutSpec().contentStartPaddingVp,
      right: this.layoutSpec().contentEndPaddingVp,
    })
    .background(this.CardBackground)
    .borderRadius(8)
    .onClick(() => this.onTap())
  }
}
