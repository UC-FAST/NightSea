/** 定位按钮握姿 crossfade 的联合容器与两个按钮的局部坐标。 */
export class LocateFadeGeometry {
  rootX: number = 0;
  rootY: number = 0;
  width: number = 0;
  height: number = 0;
  mainX: number = 0;
  mainY: number = 0;
  ghostX: number = 0;
  ghostY: number = 0;
}

/**
 * 计算包含旧/新按钮热区的联合容器，以及主按钮与幽灵按钮在容器内的局部坐标。
 * 非淡入淡出时 from 与 to 相同，容器退化为按钮本身（mainX/mainY 为 0）。
 */
export function locateFadeGeometry(fromX: number, fromY: number, toX: number, toY: number,
  hitSize: number): LocateFadeGeometry {
  const geometry: LocateFadeGeometry = new LocateFadeGeometry();
  geometry.rootX = Math.min(fromX, toX);
  geometry.rootY = Math.min(fromY, toY);
  geometry.width = Math.abs(toX - fromX) + hitSize;
  geometry.height = Math.abs(toY - fromY) + hitSize;
  geometry.mainX = toX - geometry.rootX;
  geometry.mainY = toY - geometry.rootY;
  geometry.ghostX = fromX - geometry.rootX;
  geometry.ghostY = fromY - geometry.rootY;
  return geometry;
}
