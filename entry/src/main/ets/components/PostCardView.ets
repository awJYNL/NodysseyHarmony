import { PostSummary } from '../model/ForumModels';
import { AppPalette } from '../theme/AppTheme';
import { UserAvatarView } from './UserAvatarView';

@Component
export struct PostCardView {
  @Prop post: PostSummary;
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @Prop isSelected: boolean = false;
  onSelect?: (post: PostSummary) => void;
  onAuthorClick?: (uid: number, name: string) => void;

  build() {
    Column({ space: 10 }) {
      // Top metadata row: author, board pill, badges
      Row({ space: 8 }) {
        UserAvatarView({
          imageUrl: this.post.avatarUrl,
          displayName: this.post.authorName,
          avatarSize: 22
        })
          .onClick(() => {
            if (this.onAuthorClick && this.post.authorUid > 0) {
              this.onAuthorClick(this.post.authorUid, this.post.authorName);
            }
          })

        Text(this.post.authorName || '匿名')
          .fontSize(12 * this.fontScale)
          .fontColor(this.palette.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => {
            if (this.onAuthorClick && this.post.authorUid > 0) {
              this.onAuthorClick(this.post.authorUid, this.post.authorName);
            }
          })

        if (this.post.lastActiveText.length > 0) {
          Text('·')
            .fontSize(12)
            .fontColor(this.palette.textMuted)
          Text(this.post.lastActiveText)
            .fontSize(12 * this.fontScale)
            .fontColor(this.palette.textMuted)
            .maxLines(1)
        }

        Blank()

        if (this.post.categoryTitle.length > 0) {
          Text(this.post.categoryTitle)
            .fontSize(11)
            .fontColor(this.palette.accentText)
            .backgroundColor(this.palette.accentSoft)
            .borderRadius(8)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Title
      Text(this.post.title)
        .fontSize(15.5 * this.fontScale)
        .fontWeight(this.post.isRead ? FontWeight.Regular : FontWeight.Medium)
        .fontColor(this.post.isRead ? this.palette.textSecondary : this.palette.textPrimary)
        .lineHeight(22 * this.fontScale)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      // Status badges + stats footer
      Row({ space: 6 }) {
        if (this.post.isPinned) {
          Text('置顶')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.accentText)
            .backgroundColor(this.palette.accentSoft)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        if (this.post.isAwarded) {
          Text('推荐')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.badgeGold)
            .backgroundColor(this.palette.badgeGoldSoft)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        if (this.post.isLocked) {
          Text(this.post.lockLevel > 0 ? `Lv${this.post.lockLevel}` : '只读')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.badgeDanger)
            .backgroundColor(this.palette.badgeDangerSoft)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
        if (this.post.isBlocked) {
          Text('已屏蔽')
            .fontSize(10.5)
            .fontColor(this.palette.textMuted)
            .backgroundColor(this.palette.surfaceMuted)
            .borderRadius(6)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }

        if (this.post.lastCommenterName.length > 0) {
          Text(`回复 ${this.post.lastCommenterName}`)
            .fontSize(11.5)
            .fontColor(this.palette.textMuted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }

        if (this.post.viewCount > 0) {
          Text(`${this.post.viewCount} 浏览`)
            .fontSize(11.5)
            .fontColor(this.palette.textMuted)
        }

        Row({ space: 4 }) {
          Text(`${this.post.commentCount} 回复`)
            .fontSize(11.5)
            .fontColor(this.palette.textSecondary)
          if (this.post.newReplyCount > 0) {
            Text(`+${this.post.newReplyCount}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.accentOnSolid)
              .backgroundColor(this.palette.accent)
              .borderRadius(8)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          }
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(this.isSelected ? this.palette.accentSoft : this.palette.surface)
    .borderRadius(16)
    .border({
      width: this.isSelected ? 1.2 : 0.6,
      color: this.isSelected ? this.palette.accent : this.palette.border
    })
    .onClick(() => {
      if (this.onSelect) {
        this.onSelect(this.post);
      }
    })
  }
}
