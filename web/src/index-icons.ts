// I segni degli indici: gli stessi disegni di `MerlinIcon.swift` e `CourtIcon.swift`, con le stesse coordinate.

import { svg } from "./ui.js";

type Point = readonly [x: number, y: number];
type Knot = readonly [x: number, y: number, width: number];
type Frame = readonly [x: number, y: number, width: number, height: number];

let masks = 0;

/** Un disegno di un colore solo, in cui si riempie e si ritaglia a turno: ogni ritaglio vale per ciò che c'è già. */
class Drawing {
  private group = svg("g");
  private cuts: Element | undefined;

  constructor(private readonly frame: Frame) {}

  private shape(path: string, ink: string, width?: number) {
    return svg("path", width === undefined ? { d: path, fill: ink }
      : { d: path, fill: "none", stroke: ink, "stroke-width": width, "stroke-linecap": "round", "stroke-linejoin": "round" });
  }

  fill(path: string, width?: number) {
    this.cuts = undefined;
    this.group.append(this.shape(path, "currentColor", width));
  }

  cut(path: string, width?: number) {
    if (!this.cuts) {
      const [x, y, w, h] = this.frame;
      const area = { x, y, width: w, height: h };
      const id = `icon-mask-${masks += 1}`;
      this.cuts = svg("mask", { id, maskUnits: "userSpaceOnUse", ...area }, svg("rect", { ...area, fill: "#fff" }));
      this.group = svg("g", {}, this.cuts, svg("g", { mask: `url(#${id})` }, this.group));
    }
    this.cuts.append(this.shape(path, "#000", width));
  }

  finish() { return svg("svg", { viewBox: this.frame.join(" "), "aria-hidden": "true" }, this.group); }
}

const polygon = (points: readonly Point[]) => `M${points.map(([x, y]) => `${x.toFixed(1)} ${y.toFixed(1)}`).join("L")}Z`;
const line = (points: readonly Point[]) => `M${points.map((point) => point.join(" ")).join("L")}`;
const curves = (start: Point, steps: readonly (readonly [to: Point, control: Point])[]) =>
  `M${start.join(" ")}${steps.map(([to, control]) => `Q${control.join(" ")} ${to.join(" ")}`).join("")}`;
const ellipse = (x: number, y: number, width: number, height: number) =>
  `M${x} ${y + height / 2}a${width / 2} ${height / 2} 0 1 0 ${width} 0a${width / 2} ${height / 2} 0 1 0 ${-width} 0Z`;

/** Una ciocca: un nastro morbido che passa per i punti dati, largo quanto indicato in ognuno. */
function lock(...knots: Knot[]): string {
  const spline = (a: number, b: number, c: number, d: number, t: number) =>
    0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t);
  const at = (index: number) => knots[Math.min(Math.max(index, 0), knots.length - 1)]!;
  const centers: Knot[] = [];
  for (let index = 0; index < knots.length - 1; index += 1) {
    const [a, b, c, d] = [at(index - 1), at(index), at(index + 1), at(index + 2)];
    for (let step = 0; step < 12 || (step === 12 && index === knots.length - 2); step += 1) {
      const value = (i: 0 | 1 | 2) => spline(a[i], b[i], c[i], d[i], step / 12);
      centers.push([value(0), value(1), Math.max(0, value(2))]);
    }
  }
  const [left, right]: [Point[], Point[]] = [[], []];
  centers.forEach(([x, y, width], index) => {
    const [before, after] = [centers[Math.max(index - 1, 0)]!, centers[Math.min(index + 1, centers.length - 1)]!];
    const [dx, dy] = [after[0] - before[0], after[1] - before[1]];
    const scale = width / 2 / Math.max(Math.hypot(dx, dy), 0.001);
    left.push([x + dy * scale, y - dx * scale]);
    right.push([x - dy * scale, y + dx * scale]);
  });
  return polygon([...left, ...right.reverse()]);
}

/** Un mago con il cappuccio, la barba a ciocche e un drago che sale dalla mano. */
export function merlinIcon(): Element {
  const icon = new Drawing([0, 8, 568, 692]);
  // La chioma e la barba, con il viso chiaro.
  icon.fill(curves([176, 176], [
    [[104, 262], [122, 206]], [[158, 250], [132, 262]], [[140, 304], [156, 280]], [[192, 296], [170, 306]],
    [[196, 392], [180, 344]], [[244, 500], [204, 450]], [[250, 478], [250, 490]], [[286, 548], [260, 520]],
    [[296, 506], [296, 528]], [[322, 520], [306, 516]], [[352, 460], [344, 490]], [[378, 430], [370, 450]],
    [[374, 320], [372, 380]], [[380, 200], [380, 260]], [[176, 176], [270, 208]],
  ]));
  icon.cut(curves([240, 184], [
    [[256, 274], [230, 238]], [[296, 288], [276, 272]], [[334, 292], [314, 312]], [[362, 270], [346, 276]], [[388, 190], [372, 236]],
  ]));
  // Le sopracciglia, gli occhi, il naso e la bocca.
  icon.fill(lock([242, 236, 0], [262, 219, 13], [296, 225, 12], [310, 234, 0]));
  icon.fill(lock([368, 238, 0], [356, 224, 12], [334, 229, 11], [324, 237, 0]));
  icon.fill(curves([262, 240], [[[300, 250], [284, 230]], [[262, 240], [276, 262]]]));
  icon.fill(curves([330, 252], [[[362, 242], [346, 234]], [[330, 252], [350, 264]]]));
  icon.fill(lock([318, 250, 0], [324, 276, 8], [312, 288, 8], [298, 280, 0]));
  icon.cut(curves([290, 320], [[[336, 320], [314, 310]], [[290, 320], [312, 340]]]));
  // Le ciocche.
  icon.cut(lock([214, 214, 0], [196, 246, 11], [166, 278, 0]));
  icon.cut(lock([232, 270, 0], [222, 330, 13], [236, 420, 0]));
  icon.cut(lock([262, 316, 0], [256, 380, 14], [274, 480, 0]));
  icon.cut(lock([296, 356, 0], [302, 420, 14], [292, 500, 0]));
  icon.cut(lock([334, 346, 0], [344, 400, 14], [326, 476, 0]));
  icon.cut(lock([352, 306, 0], [360, 356, 11], [356, 424, 0]));
  // Il cappuccio, staccato dal viso, con il sole sulla fronte.
  const hood = curves([274, 12], [
    [[194, 76], [222, 14]], [[130, 152], [172, 126]], [[62, 292], [56, 196]], [[176, 170], [92, 200]],
    [[388, 202], [280, 208]], [[366, 76], [398, 132]], [[274, 12], [332, 10]],
  ]);
  icon.cut(hood, 16);
  icon.fill(hood);
  icon.cut(lock([226, 66, 0], [190, 116, 11], [174, 163, 10]));
  icon.cut(polygon(Array.from({ length: 16 }, (_, step): Point => {
    const radius = step % 2 === 0 ? 32 : 13;
    return [326 + radius * Math.cos((step * Math.PI) / 8), 150 + radius * Math.sin((step * Math.PI) / 8)];
  })));
  // Il mantello.
  icon.fill(curves([92, 300], [
    [[16, 390], [40, 312]], [[0, 700], [-2, 500]], [[258, 700], [130, 700]], [[226, 520], [260, 600]],
    [[180, 390], [198, 452]], [[92, 300], [160, 316]],
  ]));
  icon.cut(lock([104, 400, 0], [158, 520, 13], [180, 720, 13]));
  icon.fill(curves([258, 566], [
    [[342, 536], [306, 566]], [[432, 566], [380, 572]], [[482, 530], [462, 556]], [[564, 700], [540, 590]],
    [[282, 700], [420, 700]], [[258, 566], [282, 630]],
  ]));
  icon.cut(lock([396, 584, 0], [428, 640, 13], [434, 720, 13]));
  // La mano.
  icon.fill(curves([346, 516], [
    [[398, 470], [362, 484]], [[436, 460], [424, 454]], [[420, 488], [444, 474]], [[456, 488], [438, 502]],
    [[478, 446], [462, 446]], [[482, 506], [498, 474]], [[432, 548], [466, 542]], [[346, 516], [384, 552]],
  ]));
  // Il drago: le ali, il corpo e la testa.
  const wing = curves([452, 330], [
    [[408, 200], [410, 262]], [[406, 424], [372, 316]], [[424, 378], [408, 398]], [[456, 392], [440, 374]], [[452, 330], [446, 360]],
  ]);
  icon.cut(wing, 24);
  icon.fill(wing);
  icon.fill(curves([462, 300], [
    [[424, 172], [424, 236]], [[520, 78], [446, 98]], [[508, 122], [506, 102]], [[564, 126], [538, 114]],
    [[530, 166], [536, 144]], [[566, 190], [550, 172]], [[500, 214], [524, 196]], [[462, 300], [478, 250]],
  ]));
  icon.cut(lock([442, 206, 0], [472, 144, 10], [512, 92, 0]));
  icon.cut(lock([476, 194, 0], [508, 160, 10], [548, 134, 0]));
  const body = lock([446, 446, 0], [476, 412, 18], [474, 368, 34], [452, 318, 38], [466, 262, 30], [506, 236, 26]);
  icon.cut(body, 16);
  icon.fill(body);
  const head = curves([486, 252], [
    [[452, 208], [476, 214]], [[496, 212], [478, 204]], [[478, 184], [492, 196]], [[526, 216], [512, 192]],
    [[564, 256], [554, 228]], [[556, 268], [566, 266]], [[522, 254], [538, 264]], [[542, 284], [528, 272]], [[486, 252], [508, 280]],
  ]);
  icon.cut(head, 20);
  icon.fill(body);
  icon.fill(head);
  icon.cut(ellipse(512, 224, 14, 11));
  return icon.finish();
}

/** Il tribunale visto dal basso, con la bilancia ritagliata nel frontone. */
export function courtIcon(): Element {
  const icon = new Drawing([14, 24, 884, 668]);
  const statue = (x: number, y: number, lean: number) => {
    icon.fill(polygon([
      [x - 12, y + 14], [x - 11 + lean * 0.6, y - 24], [x - 4 + lean, y - 34], [x + 4 + lean, y - 34],
      [x + 11 + lean * 0.6, y - 24], [x + 12, y + 14],
    ]));
    icon.fill(ellipse(x + lean - 8, y - 45, 16, 18));
  };
  const column = (top: Point, base: Point, width: number) => {
    const [half, foot, tall] = [width * 0.38, width * 0.5, 30];
    // Il fusto comincia sotto il capitello, già spostato secondo l'inclinazione.
    const neck = top[0] + ((base[0] - top[0]) * tall) / (base[1] - top[1]);
    icon.fill(polygon([
      [neck - half, top[1] + tall - 2], [neck + half, top[1] + tall], [base[0] + foot, base[1] + 3], [base[0] - foot, base[1] - 3],
    ]));
    icon.fill(polygon([
      [top[0] - half - 13, top[1] - 1], [top[0] + half + 13, top[1] + 1], [top[0] + half + 9, top[1] + 13],
      [neck + half, top[1] + tall + 1], [neck - half, top[1] + tall - 1], [top[0] - half - 15, top[1] + 11],
    ]));
  };
  const pan = (left: Point, right: Point, depth: number) =>
    `M${left.join(" ")}L${right.join(" ")}C${right[0] - 28} ${right[1] + depth} ${left[0] + 28} ${left[1] + depth} ${left.join(" ")}Z`;

  statue(236, 206, 8);
  statue(364, 146, 8);
  statue(488, 87, 6);
  statue(700, 88, 0);
  statue(785, 151, -2);
  statue(866, 212, -3);
  // Il frontone, con gli stacchi della cornice e della trabeazione.
  icon.fill(polygon([[618, 26], [895, 234], [872, 290], [842, 327], [186, 296], [216, 262], [203, 222]]));
  icon.cut(line([[446, 141], [617, 62], [690, 116]]), 9);
  icon.cut(line([[214, 258], [846, 284]]), 9);
  // La bilancia: prima un bordo pieno, che interrompe gli stacchi, poi il vuoto.
  const scales = [
    pan([268, 238], [418, 236], 66), pan([598, 236], [790, 238], 76),
    polygon([
      [408, 160], [500, 156], [552, 138], [604, 154], [706, 154], [706, 168], [600, 172], [550, 166], [504, 172], [408, 176],
    ]),
    polygon([[536, 160], [560, 162], [494, 292], [468, 290]]), ellipse(396, 148, 24, 24), ellipse(694, 142, 24, 24),
  ];
  for (const part of scales) icon.fill(part, 22);
  for (const part of scales) icon.cut(part);
  icon.cut(line([[276, 236], [408, 166], [408, 236]]), 9);
  icon.cut(line([[610, 234], [706, 160], [780, 236]]), 9);

  column([200, 310], [92, 486], 44);
  column([290, 314], [196, 498], 48);
  column([403, 319], [322, 513], 52);
  column([525, 325], [464, 530], 54);
  column([656, 331], [614, 548], 52);
  column([806, 338], [806, 570], 50);
  // La gradinata.
  icon.fill(polygon([[58, 494], [850, 588], [855, 610], [48, 515]]));
  icon.fill(polygon([[43, 527], [858, 623], [864, 648], [32, 550]]));
  icon.fill(polygon([[27, 562], [867, 661], [874, 689], [15, 588]]));
  return icon.finish();
}
