"use client";

import { useEffect, useState, type ReactNode } from "react";

import styles from "./site-header.module.css";

const COMPACT_SCROLL_THRESHOLD = 24;

export function SiteHeaderFrame({ children }: Readonly<{ children: ReactNode }>) {
  const [condensed, setCondensed] = useState(false);

  useEffect(() => {
    let animationFrame = 0;

    function updateHeaderState() {
      animationFrame = 0;
      const nextCondensed = window.scrollY > COMPACT_SCROLL_THRESHOLD;
      setCondensed((current) => (current === nextCondensed ? current : nextCondensed));
    }

    function scheduleHeaderUpdate() {
      if (animationFrame !== 0) return;
      animationFrame = window.requestAnimationFrame(updateHeaderState);
    }

    updateHeaderState();
    window.addEventListener("scroll", scheduleHeaderUpdate, { passive: true });

    return () => {
      window.removeEventListener("scroll", scheduleHeaderUpdate);
      if (animationFrame !== 0) window.cancelAnimationFrame(animationFrame);
    };
  }, []);

  return (
    <header
      className={styles.header}
      data-condensed={condensed ? "true" : "false"}
      data-opening-surface="navy"
      data-site-header
      data-site-header-state={condensed ? "pill" : "navy"}
    >
      {children}
    </header>
  );
}
