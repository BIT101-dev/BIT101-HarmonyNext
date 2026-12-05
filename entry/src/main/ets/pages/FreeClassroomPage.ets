import { FreeClassroomPageModel, BuildingClassroomState, FreeClassroomPageState } from '../services/jw/freeClassroomPageModel';
import { freeClassroomQueries } from '../services/jw/freeClassroomQueryPlatform';
import { authenticationSession } from '../services/auth/AuthenticationSession';
import { AuthFlowError } from '../services/auth/AuthFailure';
import { Logger } from '../utils/Logger';
import { uiPushUrl } from '../utils/uiContextBridge';
import {
  BuildingInfo,
  ClassroomBusyStatus,
  computeClassroomBusyStatus,
  FreeClassroomRow,
  sortFreeClassroomRowsForAndroidDisplay,
  visibleFreeClassroomBuildingsForSelectedCampus,
} from '../services/jw/freeClassroomRepository';
import { getPeriodTimesInMemory, PeriodTime } from '../services/jw/periodTimes';
import {
  DEFAULT_FREE_CLASSROOM_SETTINGS,
  FREE_CLASSROOM_APP_CAMPUS_CODE,
  FREE_CLASSROOM_APP_CAMPUS_NAME,
  FREE_CLASSROOM_APP_FREE_THRESHOLD,
  FREE_CLASSROOM_APP_HIDE_BUSY,
  FreeClassroomSettingsStore,
} from '../services/storage/FreeClassroomSettingsStore';
import {
  FREE_CLASSROOM_FAB_BOTTOM_PADDING_VP,
  FREE_CLASSROOM_FAB_GAP_VP,
  FREE_CLASSROOM_FAB_ICON_VP,
  FREE_CLASSROOM_FAB_RIGHT_PADDING_VP,
  FREE_CLASSROOM_FAB_SIZE_VP,
  FREE_CLASSROOM_ITEM_INNER_BOTTOM_PADDING_VP,
  FREE_CLASSROOM_ITEM_INNER_LEFT_PADDING_VP,
  FREE_CLASSROOM_ITEM_INNER_RIGHT_PADDING_VP,
  FREE_CLASSROOM_ITEM_INNER_TOP_PADDING_VP,
  FREE_CLASSROOM_ITEM_OUTER_HORIZONTAL_PADDING_VP,
  FREE_CLASSROOM_ITEM_OUTER_VERTICAL_PADDING_VP,
  formatNoBuildingTip,
  resolveFreeClassroomBuildingListState,
  resolveExpandedClassroomState,
  shouldRenderFreeClassroomSummaryHeader,
  shouldReloadFreeClassroomBuildingsAfterCampusStorageChange,
  shouldShowFreeClassroomBackToTop,
  shouldResetFreeClassroomCampus,
} from '../components/freeClassroom/freeClassroomUiModel';

function pad2(n: number): string {
  return n < 10 ? `0${n}` : String(n);
}

function formatClock(date: Date): string {
  return `${pad2(date.getHours())}:${pad2(date.getMinutes())}:${pad2(date.getSeconds())}`;
}

@Component
export default struct FreeClassroomPage {
  private logger = new Logger('FreeClassroomPage');
  private settingsStore = new FreeClassroomSettingsStore();
  private listScroller: Scroller = new Scroller();
  private clockTimer: number = -1;

  @State loadingBuildings: boolean = false;
  @State errorText: string = '';
  @State buildingList: BuildingInfo[] = [];
  @State expandedBuildingIds: string[] = [];
  @State classroomStates: BuildingClassroomState[] = [];
  @State nowClockText: string = formatClock(new Date());
  @State showBackToTop: boolean = false;
  @State loadedCampusCode: string = DEFAULT_FREE_CLASSROOM_SETTINGS.currentCampusCode;
  @State loadedCampusName: string = DEFAULT_FREE_CLASSROOM_SETTINGS.currentCampusName;
  @StorageLink(FREE_CLASSROOM_APP_CAMPUS_CODE) @Watch('onCampusStorageChanged') currentCampusCode: string = DEFAULT_FREE_CLASSROOM_SETTINGS.currentCampusCode;
  @StorageLink(FREE_CLASSROOM_APP_CAMPUS_NAME) @Watch('onCampusStorageChanged') currentCampusName: string = DEFAULT_FREE_CLASSROOM_SETTINGS.currentCampusName;
  @StorageLink(FREE_CLASSROOM_APP_HIDE_BUSY) hideBusyClassroom: boolean = DEFAULT_FREE_CLASSROOM_SETTINGS.hideBusyClassroom;
  @StorageLink(FREE_CLASSROOM_APP_FREE_THRESHOLD) freeMinutesThreshold: number = DEFAULT_FREE_CLASSROOM_SETTINGS.freeMinutesThreshold;

  private pageVisible: boolean = false;
  private pageRevision: number = 0;
  private bootstrapSequence: number = 0;
  private loadingSettings: boolean = false;
  private stopIdentityObserver: (() => void) | null = null;
  private stopSchoolObserver: (() => void) | null = null;
  private model = new FreeClassroomPageModel({ queries: freeClassroomQueries,
    times: () => getPeriodTimesInMemory(), version: () => authenticationSession.domainVersion('school'),
    campus: () => this.currentCampusCode,
    changed: (state: FreeClassroomPageState) => {
      this.loadingBuildings = state.loading; this.errorText = state.error;
      this.buildingList = state.buildings; this.expandedBuildingIds = state.expanded;
      this.classroomStates = state.rooms;
      if (!state.loading) {
        this.loadedCampusCode = this.currentCampusCode; this.loadedCampusName = this.currentCampusName;
      }
    },
  });

  aboutToAppear(): void {
    this.pageVisible = true;
    this.stopIdentityObserver = authenticationSession.observeIdentity(() => {
      this.pageRevision++; this.bootstrapSequence++; this.model.stop();
      this.errorText = '账号状态已改变，请重新查询';
    });
    this.stopSchoolObserver = authenticationSession.observeSchoolVersion(() => { this.model.invalidateSession(); });
    this.bootstrap();
    this.clockTimer = setInterval((): void => { this.tickClock(); }, 60000);
  }

  aboutToDisappear(): void {
    this.pageVisible = false; this.pageRevision++; this.bootstrapSequence++; this.model.stop();
    if (this.stopIdentityObserver) this.stopIdentityObserver();
    if (this.stopSchoolObserver) this.stopSchoolObserver();
    this.stopIdentityObserver = null; this.stopSchoolObserver = null;
    if (this.clockTimer >= 0) { clearInterval(this.clockTimer); this.clockTimer = -1; }
  }

  onPageHide(): void {
    this.pageVisible = false; this.pageRevision++; this.model.stop();
  }

  onPageShow(): void {
    if (!this.pageVisible) { this.pageVisible = true; this.bootstrap(); }
    else this.refreshAfterSettingsPage();
  }

  private onCampusStorageChanged(): void {
    if (!this.pageVisible || this.loadingSettings) return;
    if (!shouldReloadFreeClassroomBuildingsAfterCampusStorageChange(this.loadedCampusCode,
      this.loadedCampusName, this.currentCampusCode, this.currentCampusName)) return;
    this.bootstrapSequence++;
    this.model.start(this.currentCampusCode).catch((error: Error) => { this.logger.warn('Campus refresh failed', error); });
  }

  private async bootstrap(force: boolean = false): Promise<void> {
    const revision = this.pageRevision; const sequence = ++this.bootstrapSequence;
    this.loadingBuildings = true; this.errorText = '';
    try {
      await this.reloadSettings();
      if (!this.pageVisible || revision !== this.pageRevision || sequence !== this.bootstrapSequence) return;
      await this.model.start(this.currentCampusCode, force);
    } catch (error) {
      if (!this.pageVisible || revision !== this.pageRevision || sequence !== this.bootstrapSequence) return;
      if (!(error instanceof AuthFlowError && error.kind === 'interaction_cancelled')) {
        this.errorText = error instanceof Error ? error.message : '读取空教室设置失败，请重试';
      }
      this.loadingBuildings = false;
    }
  }

  private async reloadSettings(): Promise<void> {
    const revision = this.pageRevision;
    const campus = this.currentCampusCode; const campusName = this.currentCampusName;
    this.loadingSettings = true;
    try {
      const settings = await this.settingsStore.load();
      if (!this.pageVisible || revision !== this.pageRevision) return;
      if (campus !== this.currentCampusCode || campusName !== this.currentCampusName) return;
      this.currentCampusCode = settings.currentCampusCode; this.currentCampusName = settings.currentCampusName;
      this.hideBusyClassroom = settings.hideBusyClassroom; this.freeMinutesThreshold = settings.freeMinutesThreshold;
    } finally { this.loadingSettings = false; }
  }

  private async refreshAfterSettingsPage(): Promise<void> {
    try {
      await this.reloadSettings();
      if (!this.pageVisible) return;
      if (shouldResetFreeClassroomCampus(this.loadedCampusCode, this.loadedCampusName,
        this.currentCampusCode, this.currentCampusName)) await this.model.start(this.currentCampusCode);
      else await this.model.tick();
    } catch (error) { this.logger.warn('Reloading classroom settings failed', error); }
  }

  private tickClock(): void {
    if (!this.pageVisible) return;
    this.nowClockText = formatClock(new Date());
    this.model.tick().catch((error: Error) => { this.logger.warn('Classroom clock refresh failed', error); });
  }

  private visibleBuildingList(): BuildingInfo[] {
    return visibleFreeClassroomBuildingsForSelectedCampus(this.buildingList, this.currentCampusCode);
  }

  private findBuildingState(buildingId: string): BuildingClassroomState {
    return this.classroomStates.find(state => state.buildingId === buildingId) ?? {
      buildingId, loading: false, rows: [], errorText: '', cacheValidUntilMs: 0,
      hasResult: false, date: '', version: authenticationSession.domainVersion('school'),
    };
  }

  private isExpanded(buildingId: string): boolean { return this.expandedBuildingIds.includes(buildingId); }

  private toggleBuilding(building: BuildingInfo): void {
    this.model.toggle(building).catch((error: Error) => { this.logger.warn('Toggling classroom query failed', error); });
  }

  private classroomStatus(row: FreeClassroomRow): ClassroomBusyStatus {
    return computeClassroomBusyStatus(row, getPeriodTimesInMemory(), this.nowClockText, this.freeMinutesThreshold);
  }

  private classroomRowsForDisplay(rows: FreeClassroomRow[]): FreeClassroomRow[] {
    const periodTimes: PeriodTime[] = getPeriodTimesInMemory();
    return sortFreeClassroomRowsForAndroidDisplay(
      rows,
      periodTimes,
      this.nowClockText,
      this.freeMinutesThreshold,
      this.hideBusyClassroom,
    );
  }

  private noBuildingTip(): string {
    return formatNoBuildingTip(this.currentCampusName);
  }

  @Builder
  private LoadingTip(text: string) {
    Stack({ alignContent: Alignment.BottomStart }) {
      Text(text)
        .fontSize(14)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.schedule_tint'))
        .borderRadius(8)
      Progress({ value: 25, total: 100, type: ProgressType.Linear })
        .width('96%')
        .height(2)
        .margin({ left: 8, right: 8, bottom: 2 })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
  }

  @Builder
  private MessageTip(text: string) {
    Text(text)
      .fontSize(14)
      .fontColor($r('sys.color.ohos_id_color_text_secondary'))
      .textAlign(TextAlign.Center)
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.schedule_tint'))
      .borderRadius(8)
      .margin({ left: 10, right: 10, top: 5, bottom: 5 })
  }

  @Builder
  private BuildingHeader(building: BuildingInfo) {
    Row() {
      Column() {
        Text(building.buildingName)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(building.campusName)
          .fontSize(12)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .margin({ top: 4 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(22)
        .fontColor([$r('sys.color.ohos_id_color_text_secondary')])
        .rotate({ angle: this.isExpanded(building.buildingIndex) ? 90 : 0 })
    }
    .width('100%')
    .padding({
      left: FREE_CLASSROOM_ITEM_INNER_LEFT_PADDING_VP,
      right: FREE_CLASSROOM_ITEM_INNER_RIGHT_PADDING_VP,
      top: FREE_CLASSROOM_ITEM_INNER_TOP_PADDING_VP,
      bottom: FREE_CLASSROOM_ITEM_INNER_BOTTOM_PADDING_VP,
    })
    .backgroundColor(this.isExpanded(building.buildingIndex) ? $r('app.color.schedule_tint') : $r('sys.color.ohos_id_color_card_bg'))
    .borderRadius(8)
    .onClick(() => {
      this.toggleBuilding(building);
    })
  }

  @Builder
  private ClassroomCard(row: FreeClassroomRow) {
    Row() {
      Column() {
        Text(row.classroomName)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.classroomStatus(row).isFreeNow ? $r('app.color.classroom_free_text') : $r('app.color.classroom_busy_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`空闲时段: ${row.freePeriodsText}`)
          .fontSize(12)
          .fontColor(this.classroomStatus(row).isFreeNow ? $r('app.color.classroom_free_text') : $r('app.color.classroom_busy_text'))
          .margin({ top: 4 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        Text(this.classroomStatus(row).statusText)
          .fontSize(13)
          .fontColor(this.classroomStatus(row).isFreeNow ? $r('app.color.classroom_free_text') : $r('app.color.classroom_busy_text'))
          .maxLines(2)
          .textAlign(TextAlign.End)
        if (this.classroomStatus(row).detailText.length > 0) {
          Text(this.classroomStatus(row).detailText)
            .fontSize(12)
            .fontColor(this.classroomStatus(row).isFreeNow ? $r('app.color.classroom_free_text') : $r('app.color.classroom_busy_text'))
            .margin({ top: 3 })
            .textAlign(TextAlign.End)
        }
      }
      .alignItems(HorizontalAlign.End)
      .constraintSize({ maxWidth: 142 })
    }
    .width('100%')
    .padding({
      left: FREE_CLASSROOM_ITEM_INNER_LEFT_PADDING_VP,
      right: FREE_CLASSROOM_ITEM_INNER_RIGHT_PADDING_VP,
      top: FREE_CLASSROOM_ITEM_INNER_TOP_PADDING_VP,
      bottom: FREE_CLASSROOM_ITEM_INNER_BOTTOM_PADDING_VP,
    })
    .backgroundColor(this.classroomStatus(row).isFreeNow ? $r('app.color.classroom_free_bg') : $r('app.color.classroom_busy_bg'))
    .borderRadius(8)
  }

  @Builder
  private ExpandedBuildingContent(building: BuildingInfo) {
    Column({ space: 8 }) {
      if (this.findBuildingState(building.buildingIndex).errorText.length > 0) {
        Text(this.findBuildingState(building.buildingIndex).errorText).fontSize(13).fontColor($r('sys.color.ohos_id_color_warning'))
        if (this.findBuildingState(building.buildingIndex).rows.length > 0) {
          Text('刷新失败，以下为此前的查询结果').fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))
        }
        Button('重试查询').enabled(!this.findBuildingState(building.buildingIndex).loading)
          .onClick(() => { this.model.load(building, true); })
      }
      if (resolveExpandedClassroomState(
        this.findBuildingState(building.buildingIndex).loading,
        this.findBuildingState(building.buildingIndex).errorText,
        this.findBuildingState(building.buildingIndex).rows.length,
      ) === 'loading') {
        this.LoadingTip('正在获取教室列表...')
      } else if (resolveExpandedClassroomState(
        this.findBuildingState(building.buildingIndex).loading,
        this.findBuildingState(building.buildingIndex).errorText,
        this.findBuildingState(building.buildingIndex).rows.length,
      ) === 'empty' && this.findBuildingState(building.buildingIndex).errorText.length === 0) {
        this.MessageTip('未找到教室 :(')
      } else {
        ForEach(this.classroomRowsForDisplay(this.findBuildingState(building.buildingIndex).rows), (row: FreeClassroomRow) => {
          this.ClassroomCard(row)
        }, (row: FreeClassroomRow) => row.classroomName)
      }
    }
    .width('100%')
    .padding({ left: 25, right: 10, top: 3, bottom: 6 })
  }

  @Builder
  private BuildingItem(building: BuildingInfo) {
    Column() {
      this.BuildingHeader(building)
      if (this.isExpanded(building.buildingIndex)) {
        this.ExpandedBuildingContent(building)
      }
    }
    .width('100%')
    .padding({
      left: FREE_CLASSROOM_ITEM_OUTER_HORIZONTAL_PADDING_VP,
      right: FREE_CLASSROOM_ITEM_OUTER_HORIZONTAL_PADDING_VP,
      top: FREE_CLASSROOM_ITEM_OUTER_VERTICAL_PADDING_VP,
      bottom: FREE_CLASSROOM_ITEM_OUTER_VERTICAL_PADDING_VP,
    })
  }

  @Builder
  private FloatingButtons() {
    Column({ space: FREE_CLASSROOM_FAB_GAP_VP }) {
      if (this.showBackToTop) {
        Button({ type: ButtonType.Circle, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.arrow_up'))
            .fontSize(FREE_CLASSROOM_FAB_ICON_VP)
            .fontColor([$r('sys.color.ohos_id_color_text_primary_activated')])
        }
        .width(FREE_CLASSROOM_FAB_SIZE_VP)
        .height(FREE_CLASSROOM_FAB_SIZE_VP)
        .backgroundColor($r('app.color.schedule_tint'))
        .onClick(() => {
          this.listScroller.scrollToIndex(0, true);
        })
      }

      Button({ type: ButtonType.Circle, stateEffect: true }) {
        SymbolGlyph($r('sys.symbol.gearshape'))
          .fontSize(FREE_CLASSROOM_FAB_ICON_VP)
          .fontColor([$r('sys.color.ohos_id_color_text_primary_activated')])
      }
      .width(FREE_CLASSROOM_FAB_SIZE_VP)
      .height(FREE_CLASSROOM_FAB_SIZE_VP)
      .backgroundColor($r('app.color.schedule_tint'))
      .onClick(() => {
        uiPushUrl(this.getUIContext(), { url: 'pages/settings/FreeClassroomSettingPage' });
      })
    }
    .padding({ right: FREE_CLASSROOM_FAB_RIGHT_PADDING_VP, bottom: FREE_CLASSROOM_FAB_BOTTOM_PADDING_VP })
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      List({ scroller: this.listScroller }) {
        if (this.errorText.length > 0 && !this.loadingBuildings) {
          ListItem() {
            Column({ space: 8 }) {
              Text(this.errorText).fontSize(13).fontColor($r('sys.color.ohos_id_color_warning'))
              Button('重试获取教学楼').onClick(() => { this.bootstrap(true); })
            }.padding(12).width('100%')
          }
        }
        if (shouldRenderFreeClassroomSummaryHeader()) {
          ListItem() {
            Row().height(0)
          }
        }

        if (resolveFreeClassroomBuildingListState(
          this.loadingBuildings,
          this.errorText,
          this.visibleBuildingList().length,
        ) === 'loading') {
          ListItem() {
            this.LoadingTip('正在拉取教学楼列表...')
          }
        } else if (resolveFreeClassroomBuildingListState(
          this.loadingBuildings,
          this.errorText,
          this.visibleBuildingList().length,
        ) === 'empty' && this.errorText.length === 0 && this.noBuildingTip().length > 0) {
          ListItem() {
            this.MessageTip(this.noBuildingTip())
          }
        } else {
          ForEach(this.visibleBuildingList(), (building: BuildingInfo) => {
            ListItem() {
              this.BuildingItem(building)
            }
          }, (building: BuildingInfo) => building.buildingIndex)
        }

        ListItem() {
          Row().height(96)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onScrollIndex((firstIndex: number) => {
        this.showBackToTop = shouldShowFreeClassroomBackToTop(firstIndex);
      })

      this.FloatingButtons()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
    .id('free-classroom-page')
    .onVisibleAreaChange([0], (_expanding: boolean, ratio: number) => {
      if (ratio <= 0 && this.pageVisible) this.onPageHide();
      else if (ratio > 0 && !this.pageVisible) this.onPageShow();
    })
  }
}
