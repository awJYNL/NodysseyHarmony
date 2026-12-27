import { ModelsHelper, PostItem, TradeBadgeInfo } from '../model/Models';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { UserAvatarView } from './UserAvatarView';

/**
 * High-fidelity PostCard aligned with `nodeseek_harmony_ui.html`:
 * - Rounded 20vp white/dark surface with subtle border & micro-shadow
 * - Auto-recognized trade badges ([出] coral, [收] cyan, [已出]/[已收] muted + strikethrough + 0.65 opacity)
 * - Monospace Lv badge, timestamps, reply & view counters using native SymbolGlyph
 */
@Component
export struct PostCard {
  @Prop post: PostItem;
  @Prop tokens: ThemeTokens;
  @Prop fontScale: number = 1.0;
  @Prop isSelected: boolean = false;
  @Prop isRead: boolean = false;
  onSelect?: (post: PostItem) => void;

  private badge(): TradeBadgeInfo {
    return ModelsHelper.resolveTradeBadge(this.post, this.tokens);
  }

  build() {
    Column() {
      // Badge + Title row
      Row({ space: 8 }) {
        Text(this.badge().label)
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.badge().color)
          .backgroundColor(this.badge().bg)
          .borderRadius(6)
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .margin({ top: 2 })

        Text(ModelsHelper.stripTradePrefix(this.post.title))
          .fontSize(14.5 * this.fontScale)
          .fontWeight(this.isRead ? FontWeight.Medium : FontWeight.Bold)
          .fontColor(
            this.badge().isClosed
              ? this.tokens.textMuted
              : (this.isRead ? this.tokens.textSecondary : this.tokens.textPrimary)
          )
          .decoration({
            type: this.badge().isClosed ? TextDecorationType.LineThrough : TextDecorationType.None
          })
          .lineHeight(21 * this.fontScale)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // Optional 2-line summary (hidden on closed trade items)
      if (this.post.summary.length > 0 && !this.badge().isClosed) {
        Text(this.post.summary)
          .fontSize(12 * this.fontScale)
          .fontColor(this.tokens.textSecondary)
          .lineHeight(18 * this.fontScale)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: 6 })
      }

      // Hairline divider + Meta footer
      Divider()
        .color(this.tokens.borderSubtle)
        .strokeWidth(0.6)
        .margin({ top: 10, bottom: 8 })

      Row() {
        // Left: Avatar + @author + Lv pill
        Row({ space: 6 }) {
          UserAvatarView({
            imageUrl: this.post.avatarUrl,
            displayName: this.post.author || 'N',
            avatarSize: 20,
            cornerRadius: 6,
            fallbackColor: this.post.avatarColor
          })

          Text(`@${this.post.author}`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tokens.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 110 })

          if (this.post.level > 0) {
            Text(`Lv.${this.post.level}`)
              .fontSize(9.5)
              .fontWeight(FontWeight.Bold)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.pastelCyanText)
              .backgroundColor(this.tokens.pastelCyanBg)
              .borderRadius(5)
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
          }
        }
        .alignItems(VerticalAlign.Center)

        Blank()

        // Right: time + replies + views (monospace)
        Row({ space: 8 }) {
          if (this.post.timeAgo.length > 0) {
            Text(ThemeManager.localizeTime(this.post.timeAgo))
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textMuted)
          }

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(12)
              .fontColor([this.tokens.textMuted])
            Text(`${this.post.replies}`)
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textMuted)
            if (this.post.newReplyCount > 0) {
              Text(`+${this.post.newReplyCount}`)
                .fontSize(9.5)
                .fontWeight(FontWeight.Bold)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.brandOnSolid)
                .backgroundColor(this.tokens.brandPrimary)
                .borderRadius(6)
                .padding({ left: 4, right: 4, top: 0.5, bottom: 0.5 })
            }
          }
          .alignItems(VerticalAlign.Center)

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.eye'))
              .fontSize(12)
              .fontColor([this.tokens.textMuted])
            Text(`${this.post.views}`)
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textMuted)
          }
          .alignItems(VerticalAlign.Center)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.isRead ? this.tokens.bgCardRead : this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({
      width: this.isSelected ? 1.5 : this.tokens.cardBorderWidth,
      color: this.isSelected
        ? this.tokens.brandPrimary
        : (this.isRead ? this.tokens.borderCardRead : this.tokens.borderSubtle)
    })
    .shadow({
      radius: this.tokens.isInkPaper ? 0 : 14,
      color: this.tokens.shadowColor,
      offsetX: 0,
      offsetY: this.tokens.isInkPaper ? 0 : 4
    })
    .opacity(this.badge().isClosed ? 0.65 : 1.0)
    .onClick(() => {
      if (this.onSelect) {
        this.onSelect(this.post);
      }
    })
  }
}
