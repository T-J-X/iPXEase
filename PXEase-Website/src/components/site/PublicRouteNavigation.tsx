"use client";

import { usePathname } from "next/navigation";
import { useEffect, useMemo, useRef, useState } from "react";

import { getPublicRouteNavigationModel } from "./public-route-navigation";
import styles from "./public-route-navigation.module.css";

const COMPACT_SCROLL_THRESHOLD = 24;

function siteHeaderOffset(): number {
  const siteHeader = document.querySelector<HTMLElement>("[data-site-header]");
  return Math.ceil((siteHeader?.getBoundingClientRect().height ?? 88) + 8);
}

export function PublicRouteNavigation() {
  const pathname = usePathname() ?? "/";
  const model = useMemo(() => getPublicRouteNavigationModel(pathname), [pathname]);
  const stickyRef = useRef<HTMLDivElement>(null);
  const [condensed, setCondensed] = useState(false);
  const [activeSection, setActiveSection] = useState<string | null>(
    model?.sections.at(0)?.id ?? null,
  );
  const visibleActiveSection =
    model?.sections.some((section) => section.id === activeSection) === true
      ? activeSection
      : (model?.sections.at(0)?.id ?? null);

  useEffect(() => {
    let animationFrame = 0;

    function updateCondensedState() {
      animationFrame = 0;
      const nextCondensed = window.scrollY > COMPACT_SCROLL_THRESHOLD;
      setCondensed((current) => (current === nextCondensed ? current : nextCondensed));
    }

    function scheduleCondensedStateUpdate() {
      if (animationFrame !== 0) return;
      animationFrame = window.requestAnimationFrame(updateCondensedState);
    }

    updateCondensedState();
    window.addEventListener("scroll", scheduleCondensedStateUpdate, { passive: true });

    return () => {
      window.removeEventListener("scroll", scheduleCondensedStateUpdate);
      if (animationFrame !== 0) window.cancelAnimationFrame(animationFrame);
    };
  }, []);

  useEffect(() => {
    if (!model || model.sections.length === 0) return undefined;

    const sections = model.sections.flatMap((section) => {
      const element = document.getElementById(section.id);
      return element ? [{ element, id: section.id }] : [];
    });
    if (sections.length === 0) return undefined;

    let animationFrame = 0;

    function updateActiveSection() {
      animationFrame = 0;
      const threshold = siteHeaderOffset() + (stickyRef.current?.offsetHeight ?? 0) + 16;
      let nextActive = sections[0]?.id ?? null;
      for (const section of sections) {
        if (section.element.getBoundingClientRect().top > threshold) break;
        nextActive = section.id;
      }
      setActiveSection((current) => (current === nextActive ? current : nextActive));
    }

    function scheduleActiveSectionUpdate() {
      if (animationFrame !== 0) return;
      animationFrame = window.requestAnimationFrame(updateActiveSection);
    }

    scheduleActiveSectionUpdate();
    window.addEventListener("hashchange", updateActiveSection);
    window.addEventListener("resize", scheduleActiveSectionUpdate, { passive: true });
    window.addEventListener("scroll", scheduleActiveSectionUpdate, { passive: true });

    return () => {
      window.removeEventListener("hashchange", updateActiveSection);
      window.removeEventListener("resize", scheduleActiveSectionUpdate);
      window.removeEventListener("scroll", scheduleActiveSectionUpdate);
      if (animationFrame !== 0) window.cancelAnimationFrame(animationFrame);
    };
  }, [model]);

  if (!model) return null;

  return (
    <div
      className={styles.region}
      data-condensed={condensed ? "true" : "false"}
      data-current-route={model.currentLabel}
      data-route-navigation=""
      ref={stickyRef}
    >
      <div className={styles.shell}>
        <nav aria-label="Breadcrumb" className={styles.breadcrumbs}>
          <ol>
            {model.breadcrumbs.map((item, index) => {
              const current = index === model.breadcrumbs.length - 1;
              return (
                <li key={`${item.href ?? "text"}:${item.label}`}>
                  {index > 0 ? (
                    <span aria-hidden="true" className={styles.separator}>
                      /
                    </span>
                  ) : null}
                  {item.href ? (
                    <a href={item.href}>{item.label}</a>
                  ) : (
                    <span aria-current={current ? "page" : undefined}>{item.label}</span>
                  )}
                </li>
              );
            })}
          </ol>
        </nav>

        {model.sections.length > 0 ? (
          <nav aria-label="On this page" className={styles.sections}>
            <span className={styles.sectionLabel}>On this page</span>
            <ul>
              {model.sections.map((section) => (
                <li key={section.id}>
                  <a
                    aria-current={visibleActiveSection === section.id ? "location" : undefined}
                    href={`#${section.id}`}
                    onClick={() => setActiveSection(section.id)}
                  >
                    {section.label}
                  </a>
                </li>
              ))}
            </ul>
          </nav>
        ) : null}
      </div>
    </div>
  );
}
