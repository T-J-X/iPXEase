import type { HTMLAttributes, ReactNode } from "react";

import { classNames } from "./classNames";
import styles from "./brand.module.css";

export type MacHostContext = "display" | "laptop" | "mini" | "studio";
export type IllustrativeClientRoute = "linux" | "windows";

export interface AuthorityToClientMapProps extends Omit<
  HTMLAttributes<HTMLElement>,
  "aria-describedby" | "aria-labelledby" | "children"
> {
  /** IDs of visible route-owned heading and explanatory copy. */
  describedBy: string;
  hostContext?: MacHostContext;
  labelledBy: string;
  selectedRoute?: IllustrativeClientRoute;
}

const hostGeometry: Record<MacHostContext, ReactNode> = {
  laptop: (
    <svg
      aria-hidden="true"
      className={styles.authorityHostGeometry}
      focusable="false"
      viewBox="0 0 300 178"
    >
      <path d="M34 24h232l12 12v102H22V36zM124 24h52v6h-52M46 40h208v82H46zM22 138h256l-31 19H53zM119 147h62" />
    </svg>
  ),
  display: (
    <svg
      aria-hidden="true"
      className={styles.authorityHostGeometry}
      focusable="false"
      viewBox="0 0 300 178"
    >
      <path d="M30 18h240v122H30zM46 34h208v90H46zM128 140v18M172 140v18M101 158h98M138 132h24" />
    </svg>
  ),
  mini: (
    <svg
      aria-hidden="true"
      className={styles.authorityHostGeometry}
      focusable="false"
      viewBox="0 0 300 178"
    >
      <path d="M37 66h216l22 12v52l-22 16H37l-20-16V78zM37 66l20 12h198l20-0M57 78v52M255 78v52M75 112h82M174 112h49M233 112h4" />
    </svg>
  ),
  studio: (
    <svg
      aria-hidden="true"
      className={styles.authorityHostGeometry}
      focusable="false"
      viewBox="0 0 300 178"
    >
      <path d="M76 18h148l26 18v116l-26 18H76l-26-18V36zM76 18l22 18h152M98 36v116M224 36v116M120 60h82M120 78h82M120 96h82M120 122h54M190 122h12" />
    </svg>
  ),
};

function SourceGeometry() {
  return (
    <svg
      aria-hidden="true"
      className={styles.authorityPartyGeometry}
      focusable="false"
      viewBox="0 0 220 132"
    >
      <path d="M28 22h164v86H28zM42 35h136M42 50h136M42 65h136M42 80h96M174 80h4M174 94h4M42 94h70" />
    </svg>
  );
}

function RouterGeometry() {
  return (
    <svg
      aria-hidden="true"
      className={styles.authorityPartyGeometry}
      focusable="false"
      viewBox="0 0 230 132"
    >
      <path d="M24 46h182v54H24zM42 62h22v16H42zM74 62h22v16H74zM106 62h22v16h-22zM138 62h22v16h-22zM171 70h14M49 46V18M181 46V18M45 18h8M177 18h8" />
    </svg>
  );
}

function WindowsGeometry() {
  return (
    <svg
      aria-hidden="true"
      className={styles.authorityPartyGeometry}
      focusable="false"
      viewBox="0 0 250 150"
    >
      <path d="M26 26h154v88H26zM90 114v16M62 130h72M194 42h30v82h-30zM201 54h16M201 67h16M201 110h4" />
    </svg>
  );
}

function LinuxGeometry() {
  return (
    <svg
      aria-hidden="true"
      className={styles.authorityPartyGeometry}
      focusable="false"
      viewBox="0 0 250 150"
    >
      <path d="M56 28h166v88H56zM126 116v15M98 131h72M22 56h24v64H22zM28 67h12M28 80h12M28 108h4" />
    </svg>
  );
}

/**
 * Truth-labelled network-boot composition. SVGs carry geometry only; the same
 * HTML reading order recomposes into two normal-flow compact bands.
 */
export function AuthorityToClientMap({
  className,
  describedBy,
  hostContext = "laptop",
  labelledBy,
  selectedRoute = "windows",
  ...props
}: AuthorityToClientMapProps) {
  const windowsSelected = selectedRoute === "windows";

  return (
    <figure
      {...props}
      aria-describedby={describedBy}
      aria-labelledby={labelledBy}
      className={classNames(styles.authorityFigure, className)}
      data-host-context={hostContext}
      data-selected-route={selectedRoute}
    >
      <div className={styles.authorityMap}>
        <svg
          aria-hidden="true"
          className={styles.authorityWiring}
          focusable="false"
          viewBox="0 0 1280 900"
        >
          <path className={styles.authorityPlane} d="M92 128h1090l52 342H34z" />
          <path className={styles.authorityPlaneRule} d="M34 470h1200" />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathConceptual)}
            d="M1008 146H830v58H662l-146 72"
          />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathConceptual)}
            d="M960 398v102H680"
          />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathConceptual)}
            d="M470 390v110h130"
          />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathSelected)}
            d={windowsSelected ? "M540 570v58H330v22" : "M740 570v58h232v22"}
          />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathAlternative)}
            d={windowsSelected ? "M740 570v58h232v22" : "M540 570v58H330v22"}
          />
          <path
            className={classNames(styles.authorityPath, styles.authorityPathReturn)}
            d={windowsSelected ? "M362 752H74V416h432" : "M1010 752h196V416H534"}
          />
          <circle
            className={styles.authorityJunction}
            cx={windowsSelected ? "540" : "740"}
            cy="570"
            r="5"
          />
        </svg>

        <div className={classNames(styles.authorityBand, styles.authorityBandPrepare)}>
          <p className={styles.authorityBandTitle}>
            <span>01</span> Prepare and publish
          </p>

          <div className={classNames(styles.authorityParty, styles.authoritySource)}>
            <SourceGeometry />
            <div className={styles.authorityPartyCopy}>
              <span className={styles.authorityRole}>Separate source</span>
              <strong>Media / protected SMB</strong>
              <p>Selected input feeds the Mac host.</p>
            </div>
          </div>

          <div className={classNames(styles.authorityFlow, styles.authorityFlowSource)}>
            <strong>Source → Mac</strong>
            <span>Selected media or protected SMB input</span>
          </div>

          <div className={classNames(styles.authorityParty, styles.authorityHost)}>
            {hostGeometry[hostContext]}
            <div className={styles.authorityPartyCopy}>
              <span className={styles.authorityRole}>One Mac host · generic context</span>
              <strong>Control plane</strong>
              <p>Prepare · publish · serve · record</p>
            </div>
          </div>

          <div className={styles.authorityGate}>
            <span>Publication gate</span>
            <strong>Active generation</strong>
          </div>
        </div>

        <div className={classNames(styles.authorityBand, styles.authorityBandDeliver)}>
          <p className={styles.authorityBandTitle}>
            <span>02</span> Deliver, observe and reconcile
          </p>

          <div className={classNames(styles.authorityParty, styles.authorityRouter)}>
            <RouterGeometry />
            <div className={styles.authorityPartyCopy}>
              <span className={styles.authorityRole}>Router authority</span>
              <strong>DHCP leases</strong>
              <p>Address allocation stays with the router.</p>
            </div>
          </div>

          <div className={classNames(styles.authorityFlow, styles.authorityFlowLease)}>
            <strong>Router → route example</strong>
            <span>DHCP address lease</span>
          </div>

          <div className={classNames(styles.authorityFlow, styles.authorityFlowService)}>
            <strong>Mac → route example</strong>
            <span>ProxyDHCP · TFTP/iPXE · HTTP · protected SMB when required</span>
          </div>

          <div className={styles.authorityRouteSelector}>
            <span className={styles.authorityRole}>Illustrative route selector</span>
            <div className={styles.authorityRouteOptions}>
              <span data-selected={windowsSelected ? "true" : "false"}>Windows x86</span>
              <span data-selected={windowsSelected ? "false" : "true"}>Linux x86</span>
            </div>
            <p className={styles.authorityClientBoundary}>
              One selected illustration · not a concurrent-client claim.
            </p>
          </div>

          <div
            className={classNames(styles.authorityParty, styles.authorityWindows)}
            data-route-state={windowsSelected ? "selected" : "alternative"}
          >
            <WindowsGeometry />
            <div className={styles.authorityPartyCopy}>
              <span className={styles.authorityRole}>
                {windowsSelected ? "Selected route illustration" : "Unselected route alternative"}
              </span>
              <strong>Windows x86 route</strong>
              <p>Qualification remains route-specific.</p>
            </div>
          </div>

          <div
            className={classNames(styles.authorityParty, styles.authorityLinux)}
            data-route-state={windowsSelected ? "alternative" : "selected"}
          >
            <LinuxGeometry />
            <div className={styles.authorityPartyCopy}>
              <span className={styles.authorityRole}>
                {windowsSelected ? "Unselected route alternative" : "Selected route illustration"}
              </span>
              <strong>Linux x86 route</strong>
              <p>Qualification remains route-specific.</p>
            </div>
          </div>

          <div className={classNames(styles.authorityFlow, styles.authorityFlowReturn)}>
            <strong>
              {windowsSelected ? "Windows illustration → Mac" : "Linux illustration → Mac"}
            </strong>
            <span>Observed handoffs and retained outcome evidence</span>
          </div>

          <div className={styles.authorityTerminal}>
            <span>Terminal on the Mac</span>
            <strong>Stop / reconcile</strong>
            <p>Listeners · mounts · child processes · temporary shares</p>
          </div>
        </div>
      </div>

      <dl className={styles.authorityLedger} aria-label="Network-boot path ownership">
        <div>
          <dt>Source → Mac</dt>
          <dd>Selected source media or protected SMB input feeds the control plane.</dd>
        </div>
        <div>
          <dt>Router → selected route</dt>
          <dd>The existing router alone supplies DHCP address leases.</dd>
        </div>
        <div>
          <dt>Mac → selected route</dt>
          <dd>ProxyDHCP, TFTP/iPXE, HTTP and protected SMB when required.</dd>
        </div>
        <div>
          <dt>Selected route → Mac</dt>
          <dd>Evidence returns; Stop reconciles every resource the Mac owns.</dd>
        </div>
      </dl>
    </figure>
  );
}
