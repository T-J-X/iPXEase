import { readFileSync } from "node:fs";
import { join } from "node:path";

import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { AuthorityToClientMap, type MacHostContext } from "./AuthorityToClientMap";

function renderMap(hostContext: MacHostContext = "laptop") {
  return render(
    <>
      <h2 id="authority-map-title">How network-boot authority is divided</h2>
      <p id="authority-map-description">
        The Mac hosts boot services, while the router keeps DHCP lease authority.
      </p>
      <AuthorityToClientMap
        describedBy="authority-map-description"
        hostContext={hostContext}
        labelledBy="authority-map-title"
      />
    </>,
  );
}

const brandStyles = readFileSync(
  join(process.cwd(), "src/components/brand/brand.module.css"),
  "utf8",
);

describe("AuthorityToClientMap", () => {
  it("recomposes from its own inline container instead of the page viewport", () => {
    expect(brandStyles).toContain("container: authority-to-client-map / inline-size;");
    expect(brandStyles).toContain("@container authority-to-client-map (max-width: 56rem)");
    expect(brandStyles).toContain("@container authority-to-client-map (max-width: 30rem)");
    expect(brandStyles).not.toContain("@media (max-width: 56rem)");
    expect(brandStyles).not.toContain("@media (max-width: 30rem)");
  });

  it("keeps exact parties, authority and the non-concurrency boundary in visible HTML", () => {
    renderMap();

    expect(
      screen.getByRole("figure", {
        name: "How network-boot authority is divided",
      }),
    ).toHaveAttribute("aria-describedby", "authority-map-description");
    expect(screen.getByText("Media / protected SMB")).toBeInTheDocument();
    expect(screen.getByText("Control plane")).toBeInTheDocument();
    expect(screen.getByText("DHCP leases")).toBeInTheDocument();
    expect(screen.getByText("Windows x86 route")).toBeInTheDocument();
    expect(screen.getByText("Linux x86 route")).toBeInTheDocument();
    expect(
      screen.getByText("One selected illustration · not a concurrent-client claim."),
    ).toBeInTheDocument();
    expect(screen.getByText("Stop / reconcile")).toBeInTheDocument();
  });

  it("draws one selected illustrative route and keeps the other route visibly alternative", () => {
    const { container, rerender } = renderMap();

    expect(container.querySelectorAll('[data-route-state="selected"]')).toHaveLength(1);
    expect(container.querySelectorAll('[data-route-state="alternative"]')).toHaveLength(1);
    expect(
      screen.getByText("Windows x86", { selector: '[data-selected="true"]' }),
    ).toBeInTheDocument();

    rerender(
      <>
        <h2 id="authority-map-title">How network-boot authority is divided</h2>
        <p id="authority-map-description">
          The Mac hosts boot services, while the router keeps DHCP lease authority.
        </p>
        <AuthorityToClientMap
          describedBy="authority-map-description"
          labelledBy="authority-map-title"
          selectedRoute="linux"
        />
      </>,
    );

    expect(screen.getByRole("figure")).toHaveAttribute("data-selected-route", "linux");
    expect(container.querySelector('[data-route-state="selected"]')).toHaveTextContent(
      "Linux x86 route",
    );
    expect(container.querySelector('[data-route-state="alternative"]')).toHaveTextContent(
      "Windows x86 route",
    );
  });

  it("keeps every technical drawing decorative while HTML carries the reading order", () => {
    const { container } = renderMap();

    const drawings = container.querySelectorAll("svg");
    expect(drawings.length).toBeGreaterThanOrEqual(5);
    for (const drawing of drawings) {
      expect(drawing).toHaveAttribute("aria-hidden", "true");
      expect(drawing).toHaveAttribute("focusable", "false");
    }
    expect(screen.queryByRole("img")).not.toBeInTheDocument();

    const text = container.textContent ?? "";
    expect(text.indexOf("Separate source")).toBeLessThan(text.indexOf("One Mac host"));
    expect(text.indexOf("One Mac host")).toBeLessThan(text.indexOf("Publication gate"));
    expect(text.indexOf("Router authority")).toBeLessThan(text.indexOf("Windows x86 route"));
    expect(text.indexOf("Windows x86 route")).toBeLessThan(text.indexOf("Stop / reconcile"));
  });

  it.each<MacHostContext>(["laptop", "display", "mini", "studio"])(
    "selects original %s host geometry without changing the product claim",
    (hostContext) => {
      const { container } = renderMap(hostContext);
      const figure = screen.getByRole("figure");
      const hostDrawing = container.querySelectorAll("svg")[2];

      expect(figure).toHaveAttribute("data-host-context", hostContext);
      expect(hostDrawing?.querySelector("path")).toHaveAttribute("d");
      expect(screen.getByText("One Mac host · generic context")).toBeInTheDocument();
      expect(container).not.toHaveTextContent(/compatible|supported model|phone/i);
    },
  );
});
