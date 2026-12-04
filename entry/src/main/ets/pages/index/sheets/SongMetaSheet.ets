import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

const META_ROW_GAP: number = 2;
const META_ROW_INNER_GAP: number = 2;
const META_OPTION_ICON_SIZE: number = 26;

/** 播放页“专辑与歌手”入口菜单：展示专辑/歌手及各自歌曲数。 */
@ComponentV2
export struct SongMetaSheet {
  @Param songTitle: string = '';
  @Param albumName: string = '';
  @Param artistName: string = '';
  @Param albumCount: number = 0;
  @Param artistCount: number = 0;
  @Event onOpenAlbum: () => void = () => {
  };
  @Event onOpenArtist: () => void = () => {
  };
  @Event onClose: () => void = () => {
  };

  private countText(count: number): string {
    return I18n.plural('song_count_short', count);
  }

  private rowAccessibility(label: string, value: string, count: number): string {
    return `${label} ${value}, ${this.countText(count)}`;
  }

  @Builder
  GroupRow(symbol: Resource, label: string, value: string, count: number, onTap: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph(symbol)
        .fontSize(META_OPTION_ICON_SIZE)
        .fontColor([Theme.TEXT_2])
        .accessibilityLevel('no')

      Column({ space: META_ROW_INNER_GAP }) {
        Text(label)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
        Text(value)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(this.countText(count))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)

      Icon({ name: 'chevron-right', iconSize: 16, color: Theme.TEXT_3, strokeWidth: 1.8 })
    }
    .width('100%')
    .height(Theme.ACTION_ROW)
    .padding({ right: 14 })
    .borderRadius(Theme.R_THUMB)
    .opacity(count > 0 ? 1 : 0.4)
    .accessibilityText(this.rowAccessibility(label, value, count))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel(count > 0 ? 'yes' : 'no')
    .accessibilityGroup(true)
    .onClick(() => {
      if (count > 0) {
        onTap();
      }
    })
  }

  build() {
    Column({ space: META_ROW_GAP }) {
      SheetHeader({
        title: $r('app.string.album_artist_title'),
        subtitle: I18n.displaySongTitle(this.songTitle),
        onClose: () => {
          this.onClose();
        }
      })

      this.GroupRow($r('sys.symbol.album_sws'), I18n.t('album'), I18n.displayAlbum(this.albumName),
        this.albumCount, () => {
          this.onOpenAlbum();
        })

      this.GroupRow($r('sys.symbol.person_wave_3'), I18n.t('artist'),
        I18n.displayArtist(this.artistName), this.artistCount, () => {
          this.onOpenArtist();
        })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_CONTENT_BOTTOM_PADDING
    })
  }
}
