import promptAction from '@ohos.promptAction';
import { VpsReminderItem } from '../model/Models';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { LocalStoreService } from '../services/LocalStoreService';

/**
 * Persistent VPS expiry tracker with real add/delete and live days-remaining calculation.
 */
@Component
export struct VpsExpirySheet {
  @Prop tokens: ThemeTokens;
  @Link vpsList: VpsReminderItem[];
  @State showAddForm: boolean = false;
  @State inputName: string = '';
  @State inputSpec: string = '';
  @State inputExpiry: string = '2027-06-30';

  onClose?: () => void;

  private pillBg(days: number): string {
    if (days <= 14) {
      return this.tokens.pastelCoralBg;
    }
    if (days <= 90) {
      return this.tokens.pastelMistBg;
    }
    return this.tokens.pastelCyanBg;
  }

  private pillText(days: number): string {
    if (days <= 14) {
      return this.tokens.pastelCoralText;
    }
    if (days <= 90) {
      return this.tokens.pastelMistText;
    }
    return this.tokens.pastelCyanText;
  }

  private async addVps(): Promise<void> {
    const name = this.inputName.trim();
    const expiry = this.inputExpiry.trim();
    if (name.length === 0) {
      promptAction.showToast({ message: '请输入机器名称' });
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(expiry) || isNaN(Date.parse(`${expiry}T00:00:00`))) {
      promptAction.showToast({ message: '到期日期请按 YYYY-MM-DD 格式填写' });
      return;
    }
    const item: VpsReminderItem = {
      id: `vps_${Date.now()}`,
      name: name,
      priceSpec: this.inputSpec.trim() || '自定义续费',
      expiryDate: expiry,
      daysLeft: LocalStoreService.computeDaysLeft(expiry)
    };
    const next = [...this.vpsList, item].sort((a: VpsReminderItem, b: VpsReminderItem) => a.daysLeft - b.daysLeft);
    this.vpsList = next;
    await LocalStoreService.getInstance().saveVpsList(next);
    this.inputName = '';
    this.inputSpec = '';
    this.showAddForm = false;
    promptAction.showToast({ message: `已保存「${item.name}」` });
  }

  private async removeVps(id: string): Promise<void> {
    const next = this.vpsList.filter((it: VpsReminderItem) => it.id !== id);
    this.vpsList = next;
    await LocalStoreService.getInstance().saveVpsList(next);
    promptAction.showToast({ message: '已删除该 VPS 记录' });
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Text(`我的 VPS 到期提醒 (${this.vpsList.length}台)`)
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text(this.showAddForm ? '收起' : '+ 添加')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandPrimary)
            .padding({ left: 10, right: 12, top: 4, bottom: 4 })
            .onClick(() => {
              this.showAddForm = !this.showAddForm;
            })
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        if (this.showAddForm) {
          Column({ space: 8 }) {
            TextInput({ placeholder: '机器名称，如：瓦工 DC6 The Plan', text: this.inputName })
              .height(40)
              .fontSize(13)
              .fontColor(this.tokens.textPrimary)
              .placeholderColor(this.tokens.textMuted)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(12)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => {
                this.inputName = v;
              })

            Row({ space: 8 }) {
              TextInput({ placeholder: '续费价格，如 $49.9/年', text: this.inputSpec })
                .layoutWeight(1)
                .height(40)
                .fontSize(12.5)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.textPrimary)
                .placeholderColor(this.tokens.textMuted)
                .backgroundColor(this.tokens.bgCard)
                .borderRadius(12)
                .padding({ left: 10, right: 10 })
                .onChange((v: string) => {
                  this.inputSpec = v;
                })

              TextInput({ placeholder: 'YYYY-MM-DD', text: this.inputExpiry })
                .layoutWeight(1)
                .height(40)
                .fontSize(12.5)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.textPrimary)
                .placeholderColor(this.tokens.textMuted)
                .backgroundColor(this.tokens.bgCard)
                .borderRadius(12)
                .padding({ left: 10, right: 10 })
                .onChange((v: string) => {
                  this.inputExpiry = v;
                })
            }
            .width('100%')

            Button('保存 VPS 记录')
              .width('100%')
              .height(38)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandOnSolid)
              .backgroundColor(this.tokens.brandPrimary)
              .borderRadius(12)
              .onClick(() => {
                void this.addVps();
              })
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.tokens.bgElevated)
          .borderRadius(16)
        }

        if (this.vpsList.length === 0) {
          Column({ space: 8 }) {
            Text('还没有记录任何 VPS')
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.tokens.textSecondary)
            Text('点击右上角「+ 添加」记录你的服务器到期时间，本地自动按剩余天数排序提醒')
              .fontSize(11.5)
              .fontColor(this.tokens.textMuted)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding({ top: 24, bottom: 24, left: 16, right: 16 })
          .backgroundColor(this.tokens.bgElevated)
          .borderRadius(16)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.vpsList, (item: VpsReminderItem) => {
                Row({ space: 8 }) {
                  Column({ space: 3 }) {
                    Text(item.name)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.tokens.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${item.priceSpec} · ${item.expiryDate} 到期`)
                      .fontSize(11)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textMuted)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(item.daysLeft < 0 ? `已过期 ${Math.abs(item.daysLeft)} 天` : `剩 ${item.daysLeft} 天`)
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.pillText(item.daysLeft))
                    .backgroundColor(this.pillBg(item.daysLeft))
                    .borderRadius(12)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })

                  Stack() {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(12)
                      .fontColor([this.tokens.textMuted])
                  }
                  .width(26)
                  .height(26)
                  .borderRadius(13)
                  .backgroundColor(this.tokens.bgCard)
                  .onClick(() => {
                    void this.removeVps(item.id);
                  })
                }
                .width('100%')
                .padding(12)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(16)
              }, (item: VpsReminderItem) => `${item.id}_${item.daysLeft}`)
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: 320 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
  }
}
