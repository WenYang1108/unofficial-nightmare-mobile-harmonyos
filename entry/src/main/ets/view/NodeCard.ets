/**
 * One node on the canvas.
 *
 * A dedicated @Component so that dragging / selecting / running a node only re-renders
 * that card (the node is an @Observed object shared with the page via @ObjectLink).
 * The page listens to the callbacks to redraw wires and persist the flow.
 */
import { Catalog } from '../model/Catalog';
import { GraphNode, NodeDef, PortDef, WidgetDef } from '../model/Types';
import { CARD_W, HEADER_H, PORT_ROW, SUMMARY_H, portLabel, typeColor, widgetShort } from '../model/Layout';

@Component
export struct NodeCard {
  @ObjectLink node: GraphNode;
  @Prop zoom: number = 1;
  @Prop panX: number = 0;
  @Prop panY: number = 0;
  @Prop selected: boolean = false;
  @Prop accent: string = '#7C5CFF';
  @Prop pending: string = '';
  @Prop editSeq: number = 0;
  @State dragging: boolean = false;
  private dragX: number = 0;
  private dragY: number = 0;

  onMoved: () => void = () => {};
  onMovedEnd: () => void = () => {};
  onSelect: (id: string) => void = (id: string) => {};
  onPortTap: (id: string, port: string, isInput: boolean) => void = (id: string, port: string, isInput: boolean) => {};
  onPortDragStart: (id: string, port: string) => void = (id: string, port: string) => {};
  onPortDragMove: (dx: number, dy: number) => void = (dx: number, dy: number) => {};
  onPortDragEnd: (dx: number, dy: number) => void = (dx: number, dy: number) => {};
  onPortDragCancel: () => void = () => {};
  onDelete: (id: string) => void = (id: string) => {};

  private def(): NodeDef {
    return Catalog.get(this.node.type) as NodeDef;
  }

  private borderTone(): string {
    const s: string = this.node.runState;
    if (s === 'err') {
      return '#FF5C5C';
    }
    if (s === 'run') {
      return '#FFD166';
    }
    if (s === 'ok') {
      return '#2BD9A8';
    }
    if (this.selected) {
      return this.accent;
    }
    if (this.dragging) {
      return '#4A5A8C';
    }
    return '#2A3558';
  }

  private summary(): string {
    // read editSeq so the card refreshes when a widget is edited in the inspector
    if (this.editSeq < 0) {
      return '';
    }
    const def: NodeDef = this.def();
    let out: string = '';
    let shown: number = 0;
    for (let i = 0; i < def.widgets.length && shown < 2; i++) {
      const w: WidgetDef = def.widgets[i];
      if (w.type === 'text') {
        continue;
      }
      let piece: string = '';
      if (w.type === 'image') {
        piece = this.node.get(def, w.name).length > 0 ? '图片:已选' : '图片:未选';
      } else if (w.type === 'string') {
        const v: string = this.node.get(def, w.name);
        if (v.length === 0) {
          continue;
        }
        piece = `${widgetShort(w.name)}:${v.length > 10 ? v.substring(0, 10) + '…' : v}`;
      } else {
        piece = `${widgetShort(w.name)}:${this.node.get(def, w.name)}`;
      }
      if (out.length > 0) {
        out += '  ';
      }
      out += piece;
      shown++;
    }
    return out;
  }

  @Builder
  inputRow(port: PortDef) {
    Row({ space: 6 }) {
      Text('●')
        .fontSize(15)
        .fontColor(this.pending.length > 0 ? this.accent : typeColor(port.type))
      Text(portLabel(port.name))
        .fontSize(12)
        .fontColor(this.pending.length > 0 ? '#E6EBFF' : '#AEB9DA')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height(PORT_ROW)
    .width('100%')
    .justifyContent(FlexAlign.Start)
    .padding({ left: 10, right: 6 })
    .onClick(() => {
      this.onPortTap(this.node.id, port.name, true);
    })
  }

  @Builder
  outputRow(port: PortDef) {
    Row({ space: 6 }) {
      Text(portLabel(port.name))
        .fontSize(12)
        .fontColor(this.pending === `${this.node.id}:${port.name}` ? '#FFFFFF' : '#AEB9DA')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('●')
        .fontSize(15)
        .fontColor(this.pending === `${this.node.id}:${port.name}` ? this.accent : typeColor(port.type))
    }
    .height(PORT_ROW)
    .width('100%')
    .justifyContent(FlexAlign.End)
    .padding({ left: 6, right: 10 })
    .onClick(() => {
      this.onPortTap(this.node.id, port.name, false);
    })
    .gesture(
      PanGesture({ fingers: 1, distance: 3 })
        .onActionStart(() => {
          this.onPortDragStart(this.node.id, port.name);
        })
        .onActionUpdate((e: GestureEvent) => {
          this.onPortDragMove(e.offsetX, e.offsetY);
        })
        .onActionEnd((e: GestureEvent) => {
          this.onPortDragEnd(e.offsetX, e.offsetY);
        })
        .onActionCancel(() => {
          this.onPortDragCancel();
        })
    )
  }

  build() {
    Column() {
      Row({ space: 6 }) {
        Text(this.def().tier === 1 ? '◆' : '●')
          .fontSize(11)
          .fontColor(this.def().tier === 1 ? '#FF7A5C' : '#2BD9A8')
        Text(this.def().title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.selected) {
          Text('✕')
            .fontSize(16)
            .fontColor('#FF9A9A')
            .padding({ left: 8, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              this.onDelete(this.node.id);
            })
        }
        Text(this.node.id)
          .fontSize(10)
          .fontColor('#5D6A96')
      }
      .width('100%')
      .height(HEADER_H)
      .padding({ left: 12, right: 8 })

      Row() {
        Column({ space: 0 }) {
          ForEach(this.def().inputs, (p: PortDef) => {
            this.inputRow(p);
          }, (p: PortDef) => `i-${p.name}`)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 0 }) {
          ForEach(this.def().outputs, (p: PortDef) => {
            this.outputRow(p);
          }, (p: PortDef) => `o-${p.name}`)
        }
        .alignItems(HorizontalAlign.End)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 4, right: 4 })

      if (this.def().widgets.length > 0) {
        Text(this.summary())
          .fontSize(10)
          .fontColor('#8792BC')
          .width('100%')
          .height(SUMMARY_H)
          .padding({ left: 12, right: 12 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width(CARD_W)
    .backgroundColor(this.selected ? '#1A2242' : '#141B33')
    .borderRadius(14)
    .border({ width: this.selected || this.dragging ? 2 : 1, color: this.borderTone() })
    .position({
      x: this.panX + this.zoom * this.node.x,
      y: this.panY + this.zoom * this.node.y
    })
    .scale({ x: this.zoom, y: this.zoom, centerX: 0, centerY: 0 })
    .zIndex(this.dragging ? 6 : (this.selected ? 4 : 1))
    .onClick(() => {
      this.onSelect(this.node.id);
    })
    .gesture(
      PanGesture({ fingers: 1, distance: 6 })
        .onActionStart(() => {
          this.dragging = true;
          this.dragX = this.node.x;
          this.dragY = this.node.y;
        })
        .onActionUpdate((e: GestureEvent) => {
          this.node.x = this.dragX + e.offsetX / this.zoom;
          this.node.y = this.dragY + e.offsetY / this.zoom;
          this.onMoved();
        })
        .onActionEnd(() => {
          this.dragging = false;
          this.onMovedEnd();
        })
        .onActionCancel(() => {
          this.dragging = false;
          this.onMovedEnd();
        })
    )
  }
}
