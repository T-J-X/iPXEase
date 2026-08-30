import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type ScenePurpose = "answer" | "authority" | "decision" | "evidence" | "operation";
export type SceneTone = "atmosphere" | "light" | "near-black" | "white";

export type SceneProps = Omit<ComponentPropsWithRef<"section">, "children"> & {
  "aria-labelledby": string;
  children: ReactNode;
  purpose: ScenePurpose;
  tone: SceneTone;
};

function sceneTheme(tone: SceneTone) {
  if (tone === "near-black") {
    return "dark";
  }

  if (tone === "atmosphere") {
    return undefined;
  }

  return "light";
}

export function Scene({ children, className, purpose, tone, ...props }: SceneProps) {
  return (
    <section
      {...props}
      className={clsx(styles.scene, className)}
      data-purpose={purpose}
      data-theme={sceneTheme(tone)}
      data-tone={tone}
    >
      {children}
    </section>
  );
}

export type ToneSceneProps = Omit<SceneProps, "tone">;

export function NearBlackScene(props: ToneSceneProps) {
  return <Scene tone="near-black" {...props} />;
}

export function WhiteScene(props: ToneSceneProps) {
  return <Scene tone="white" {...props} />;
}

export function LightScene(props: ToneSceneProps) {
  return <Scene tone="light" {...props} />;
}

export function AtmosphereScene(props: ToneSceneProps) {
  return <Scene tone="atmosphere" {...props} />;
}
