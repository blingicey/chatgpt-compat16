"""Regenerate the implementation and site index in LAYOUT.md from COVER and 342."""
from collections import defaultdict
from difflib import SequenceMatcher
from functools import lru_cache
from pathlib import Path
import re
import sys

from layout_scan import scan


# Match the complete COVER target name. Geometry codes are defined above the
# generated table. Each reason is for a specific shim, not an OS equivalence claim.
RULES = [
    (r'View.containerRelativeFrame.*','相对','已按请求轴读取滚动区域，并对直接横向分页预供首次长度。重排结果和非滚动容器限制见实测。'),
    (r'View.scrollClipDisabled','裁剪','已按视口恢复越界显示，最后一个请求释放时恢复原裁剪。见实测。'),
    (r'View.contentMargins.*|SafeAreaPaddingModifier','边距','安全区模拟有正交轴扩张风险，负责人负责。'),
    (r'View.presentationSizing','弹层','已将拟合高度转为系统 detent，page 与显式选择保留，见弹层实测。'),
    (r'View.presentation(CompactAdaptation.*|CornerRadius|ContentInteraction|BackgroundInteraction|Background)',
     '弹层','16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。'),
    (r'View.popover.*','弹层','系统 popover，箭头使用 top，适配为 sheet 后按系统可用区排版。'),
    (r'View.listSectionSpacing|ListSectionSpacingTraitKey|EnvironmentValues.listSectionSpacing',
     '分区','自有 trait 和环境不等于系统 List 采用的间距。必须保持应用内联写死的双修饰器布局。'),
    ('Section','分区','经独立库构造系统 Section。isExpanded 被忽略，未证实际有折叠的内联构造。'),
    (r'.*SubviewsCollection.*|Subview|GroupElementsOfContent|Group.subviews',
     '子项','真实变参子树。切片只遍历范围，容器和间距由调用方决定。'),
    (r'ForEach.(sections|subviews)|GroupSectionsOfContent|Group.sections',
     '子项','静态拆分，动态内容可退化为整组一项，子项数量和间隙有风险。'),
    (r'_ContainerValueWritingModifier|ContainerValueKey|IsSelectionEnabledTraitKey',
     '透传','写入或读取特征，布局取决于消费方。'),
    (r'ContentUnavailableView.*|SearchUnavailableContent.*',
     '空态','标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。'),
    (r'Tab.*|_TupleTabContent|ForEach.TabContent|DefaultTabLabel',
     '标签','转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。'),
    (r'View.toolbarVisibility|View.toolbarBackgroundVisibility','栏位','系统 toolbar/toolbarBackground，导航栏或标签栏可改变安全区。'),
    (r'View.toolbarTitleDisplayMode','栏位','inline 映射系统 inline。inlineLarge 回退 inline，未认定实际使用。'),
    (r'View.toolbar','栏位','不移除默认项，若有侧栏开关可能占横向空间。'),
    (r'LimitedAvailabilityToolbarContent','栏位','交给 16 工具栏，擦除后的项分组与行宽未证。'),
    (r'View.searchable','栏位','系统搜索和背景绑定，导航栏安全区归系统。按范围不改搜索。'),
    (r'Layout._makeLayoutView','图入口','16 直接驱动 Layout。显式走新图默认入口返回空输出，未证实际派发。'),
    (r'UIView(Controller)?Representable._layoutOptions','图入口','默认选项为空，不重写 sizeThatFits。仅测返回值不能证明每个 UIKit 控件排版。'),
    (r'UIView(Controller)?Representable.animate','透传','动画上下文不替换底层控件，终态由调用者设置。'),
    (r'View.gesture|UIGestureRecognizerRepresentable','透传','手势挂接不增加前景布局项，坐标及命中非版面判据。'),
    (r'Map.*|ForEach.map|View.mapStyle|View.onMapCameraChange','地图','系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。'),
    (r'Shape.size.*','形状','仅指定路径矩形和锚点，外部仍接受 Shape 提案。未推断额外固定外框。'),
    (r'Shape.buttonBorder|ButtonBorderShape.*','形状','自动轮廓、近似圆角或胶囊。非方形按钮的边界形状和系统内边距未证。'),
    (r'_ShapeSubtraction','形状','尺寸由左形状决定，差集只作用于路径。'),
    (r'Stroke.*ShapeView','形状','原生填充、描边、背景。内描边按半线宽内缩路径。'),
    (r'View.textEditorStyle|PlainTextEditorStyle','文本','plain 隐藏滚动背景，文本容器由 16 管理，行内缩进未证。'),
    (r'TextField.selection','文本','交给系统 TextField，包括指定轴，选择绑定不参与测量。'),
    (r'View.labelsVisibility','文本','hidden 转 labelsHidden，其他值沿用继承设置。'),
    (r'View.fontDesign','文本','经独立库走系统支持的字体设计，字宽和基线依赖系统。'),
    (r'.*typesettingLanguage.*','文本','忽略语言覆盖。断行、理想宽度和行数可能不同，不更改应用语言。'),
    (r'_TextRendererViewModifier|Text.LayoutKey','文本','保留系统文本，未应用自定义绘制外扩或 renderer 尺寸。'),
    (r'View.containerBackground','绘制','普通背景可延伸到安全区。没有在更外层容器绘制，不加内容间距。'),
    (r'View.visualEffect|EmptyVisualEffect','绘制','背景读几何后变换。位置和缩放可能晚于首帧，非前景占位。'),
    (r'View.scrollTransition','绘制','使用 identity 相位。滚动时缩放和绘制边界可能有差异。'),
    (r'_LayoutDirectionBehaviorEffect','绘制','走 16 镜像效果，不改 stack 排列次序。'),
    (r'View.scrollTargetLayout|View.onScrollTargetVisibilityChange',
     '子项','目标监听可重包栈和变参子树，测量来自背景，间距和惰性复用需核对。'),
    (r'View.defaultScrollAnchor.*|View.scrollPosition.*|View.scrollTargetBehavior|.*ScrollTargetBehavior',
     '滚动','按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。'),
    (r'View.onScroll.*|View.scrollBounceBehavior|View.onGeometryChange',
     '透传','用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。'),
    (r'View.coordinateSpace','透传','系统命名坐标，不改布局。最近滚动空间及其他容器的 bounds 仍有限制。'),
    (r'Image.resource','资源','同名系统图片。天然尺寸由资源决定，本宿主不载入应用资源。'),
    (r'Color.*|.*ShapeStyle.*|Text.foregroundStyle|PlaceholderTextShapeStyle|View.colorEffect',
     '绘制','颜色、材质或着色回退，不添加前景布局项。'),
    (r'View.(navigationDestination|fileExporter)|WindowGroup.lazyContent',
     '系统','系统导航、文件面板或窗口决定容器和安全区，仅内部内容决定子树度量。'),
    (r'.*[Kk]eyframeAnimator.*|.*[Pp]haseAnimator|PlaceholderContentView',
     '子项','阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。'),
    (r'View.animation|View.transaction|TransactionKey|_ValueTransactionModifier|Transition.apply|'
     r'View.matchedTransitionSource.*|View.navigationTransition|_GeometryGroupEffect',
     '透传','静止时不另设尺寸，动画中间帧、合成和过渡有降级。'),
    (r'UITrait.*|Environment.*|View.environment|LazyState|Bindable',
     '环境','值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。'),
    (r'.*accessibility.*','透传','无障碍附件或启用标记不增加可见标签。'),
    (r'View.(hoverEffect|scrollIndicatorsFlash|focusEffectDisabled|menuActionDismissBehavior|'
     r'sensoryFeedback.*|onKeyPress.*|onTapGesture|onContinuousHover|onChange.*)',
     '透传','事件、反馈或指针效果不单独请求空间。'),
]


def classify(key):
    for pattern,kind,reason in RULES:
        if re.fullmatch(re.sub(r'\.(?!\*)', r'\\.', pattern), key):
            return kind,reason
    raise ValueError(key)


@lru_cache(None)
def correspondence(root, file):
    prev = (root/'shim'/file).read_text(encoding='utf8').splitlines()
    curr = (Path('shim')/file).read_text(encoding='utf8').splitlines()
    result = {}
    for code,i,j,k,l in SequenceMatcher(None,prev,curr,autojunk=False).get_opcodes():
        if code=='equal':
            result.update((i+x+1,k+x+1) for x in range(j-i))
        elif code=='replace' and j-i==1:
            result[i+1]=k+1
    # Match changed bodies by the still unique declaration where possible.
    for i,old in enumerate(prev,1):
        if i in result or 'public func ' not in old:
            continue
        sig = old.split(' -> ')[0].replace('@ViewBuilder ','').strip()
        hits = [n for n,v in enumerate(curr,1) if sig in v]
        if len(hits)==1:
            result[i]=hits[0]
    return result


def report(app,cover,sites,out):
    summary,calls = scan(app,cover,sites,out)
    by = defaultdict(list)
    for name,image,pc,func,args,candidate in calls:
        by[name].append((image,pc,candidate))
    result = ['|目标|实现|调用数与偏移例|候选模块|几何|判断与处置依据|','|---|---|---|---|---|---|']
    for key,entries in sorted(summary.items()):
        if key.startswith('NULL.'):
            continue
        kind,note = classify(key)
        file,line = entries[0]['implementation'].split(':')
        line = correspondence(cover.parent,file).get(int(line))
        if not line:
            raise ValueError((key,file))
        link = f'[{file}:{line}](../shim/{file}#L{line})'
        sample = by[key]
        groups = defaultdict(list)
        for image,pc,owner in sample:
            groups[image].append(pc)
        positions = ' '.join(img+'+'+','.join(pcs[:3])+('…' if len(pcs)>3 else '')
                           for img,pcs in groups.items()) or '未见直接调用'
        modules = [name.split('=')[0] for e in entries for name in e['modules'].split(',') if name and name!='?']
        visible = '、'.join(list(dict.fromkeys(modules))[:2]) or '未归属'
        result.append(f'|{key}|{link}|{len(sample)} · {positions}|{visible}|{kind}|{note}|')
    assert len(result)==189
    doc = out/'LAYOUT.md'
    begin,end = '<!-- BEGIN index -->','<!-- END index -->'
    content = doc.read_text(encoding='utf8') if doc.exists() else begin+'\n'+end+'\n'
    before,after = content.split(begin)
    doc.write_text(before+begin+'\n'+'\n'.join(result)+'\n'+end+after.split(end)[1],encoding='utf8')
    print('indexed',len(result)-2)


if __name__=='__main__':
    report(*map(Path,sys.argv[1:]))
