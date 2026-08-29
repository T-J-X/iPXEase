import type { IsoDateTime } from "../../shared";
import type { Clock } from "../clock";

export class FakeClock implements Clock {
  public constructor(private current: IsoDateTime) {}

  public now(): IsoDateTime {
    return this.current;
  }

  public set(value: IsoDateTime): void {
    this.current = value;
  }
}
