import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type ScenePurpose = "answer" | "authority" | "decision" | "evidence" | "operation";
export type SceneTone = "bone" | "graphite";

export type SceneProps = Omit<ComponentPropsWithRef<"section">, "children"> & {
  "aria-labelledby": string;
  children: ReactNode;
  purpose: ScenePurpose;
  tone: SceneTone;
};

export function Scene({ children, className, purpose, tone, ...props }: SceneProps) {
  return (
    <section
      {...props}
      className={clsx(styles.scene, className)}
      data-purpose={purpose}
      data-theme={tone === "graphite" ? "dark" : undefined}
      data-tone={tone}
    >
      {children}
    </section>
  );
}

export type ToneSceneProps = Omit<SceneProps, "tone">;

export function GraphiteScene(props: ToneSceneProps) {
  return <Scene tone="graphite" {...props} />;
}

export function BoneScene(props: ToneSceneProps) {
  return <Scene tone="bone" {...props} />;
}
