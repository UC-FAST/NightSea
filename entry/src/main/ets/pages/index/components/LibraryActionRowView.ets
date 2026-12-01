import { I18n } from '../../../common/I18n';
import { PlayAllHeader } from '../../../components/PlayAllHeader';

/** 曲库列表上方的「播放全部」操作行。 */
@ComponentV2
export struct LibraryActionRowView {
  @Param playAllText: string = '';
  @Param showSource: boolean = false;
  @Param showManage: boolean = false;
  @Param sortIconName: string = 'sort';
  @Param sourceFilter: number = 0;
  @Event onSource: () => void = () => {
  };
  @Event onPlayAll: () => void = () => {
  };
  @Event onSort: () => void = () => {
  };
  @Event onManage: () => void = () => {
  };

  build() {
    PlayAllHeader({
      playAllText: this.playAllText.length > 0
        ? this.playAllText : I18n.t('play_all_count', 0),
      textShadow: true,
      showSource: this.showSource,
      showSort: true,
      showManage: this.showManage,
      sortIconName: this.sortIconName,
      sourceFilter: this.sourceFilter,
      onSource: () => {
        this.onSource();
      },
      onPlayAll: () => {
        this.onPlayAll();
      },
      onSort: () => {
        this.onSort();
      },
      onManage: () => {
        this.onManage();
      }
    })
  }
}
