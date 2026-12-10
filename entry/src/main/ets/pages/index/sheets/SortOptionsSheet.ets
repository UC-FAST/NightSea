import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { SortDirectionToggle, SortOptionRow } from '../../../components/SortControls';
import { resolveAscending, SortOptionSpec } from '../../../common/library/LibraryTypes';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';

/** 通用排序面板：方向按钮只翻转，行点击按选项方向策略应用。 */
@ComponentV2
export struct SortOptionsSheet {
  @Param options: SortOptionSpec[] = [];
  @Param selectedMode: number = 0;
  @Param ascending: boolean = true;
  @Event onClose: () => void = () => {
  };
  @Event onToggleDirection: () => void = () => {
  };
  @Event onSelect: (mode: number, ascending: boolean) => void = () => {
  };
  @Local private sortFlipScaleY: number = 1;

  aboutToAppear(): void {
    this.sortFlipScaleY = this.ascending ? -1 : 1;
  }

  @Monitor('ascending')
  onAscendingChanged(): void {
    this.getUIContext().animateTo({
      duration: 180,
      curve: Theme.EASE
    }, () => {
      this.sortFlipScaleY = this.ascending ? -1 : 1;
    });
  }

  @Builder
  DirectionToggle() {
    SortDirectionToggle({
      ascending: this.ascending,
      scaleY: this.sortFlipScaleY,
      onToggle: () => {
        this.onToggleDirection();
      }
    })
  }

  @Builder
  SortRow(opt: SortOptionSpec) {
    SortOptionRow({
      label: I18n.t(opt.labelKey),
      selected: this.selectedMode === opt.mode,
      onTap: () => {
        this.onSelect(opt.mode, resolveAscending(opt.onSelectDirection, this.ascending));
      }
    })
  }

  @Builder
  OptionsContent() {
    ForEach(this.options, (opt: SortOptionSpec) => {
      this.SortRow(opt)
    }, (opt: SortOptionSpec) => `${opt.mode}`)
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.sort_by'),
      padPreset: SheetPadPreset.TIGHT,
      onClose: () => {
        this.onClose();
      },
      trailing: (): void => {
        this.DirectionToggle()
      },
      content: (): void => {
        this.OptionsContent()
      }
    })
  }
}
