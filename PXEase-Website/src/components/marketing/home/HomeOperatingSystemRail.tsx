import type { CSSProperties, ReactNode } from "react";
import {
  siAlmalinux,
  siAlpinelinux,
  siArchlinux,
  siArtixlinux,
  siCachyos,
  siCentos,
  siDebian,
  siElementary,
  siEndeavouros,
  siFedora,
  siGarudalinux,
  siGentoo,
  siKalilinux,
  siKde,
  siLinuxmint,
  siManjaro,
  siMxlinux,
  siNixos,
  siOpensuse,
  siPopos,
  siQubesos,
  siRedhat,
  siRockylinux,
  siSlackware,
  siSolus,
  siSteam,
  siTails,
  siUbuntu,
  siUbuntumate,
  siVoidlinux,
  siXubuntu,
  siZorin,
  type SimpleIcon,
} from "simple-icons";

import { ScrollingRail } from "@/components/site/ScrollingRail";
import { Container } from "@/components/ui/Container";

import styles from "./home-rails.module.css";

// cspell:ignore Almalinux Alpinelinux Archlinux Artix Artixlinux Bazzite Cachy Cachyos
// cspell:ignore Endeavouros Garuda Garudalinux Kalilinux Linuxmint Mxlinux Nixos Opensuse
// cspell:ignore Popos Qubes Qubesos Rockylinux Ubuntumate Voidlinux Zorin

type OperatingSystemFamily = Readonly<{
  icon: ReactNode | SimpleIcon;
  name: string;
}>;

function WindowsLogo() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24">
      <path d="M2 3.2 10.7 2v9.25H2V3.2Zm9.7-1.34L22 0.4v10.85H11.7V1.86ZM2 12.25h8.7v9.28L2 20.33v-8.08Zm9.7 0H22V23.6l-10.3-1.45v-9.9Z" />
    </svg>
  );
}

function BazziteLogo() {
  return (
    <svg aria-hidden="true" viewBox="0 0 500 500">
      <path
        d="M0 100C0 44.77 44.77 0 100 0h150c138.07 0 250 111.93 250 250S388.07 500 250 500 0 388.07 0 250V100Z"
        fill="#6251d6"
      />
      <path
        d="M128 0h64v128h134.19C382.42 128 428 173.58 428 229.82 428 339.27 339.27 428 229.82 428 173.58 428 128 382.42 128 326.19V192H0v-64h128V0Zm64 192v134.19c0 20.88 16.93 37.81 37.82 37.81C303.92 364 364 303.92 364 229.82c0-20.89-16.93-37.82-37.81-37.82H192Z"
        fill="#fff"
        fillOpacity=".72"
      />
      <path
        d="M192 60c0-16.57-13.43-30-30-30h-4c-16.57 0-30 13.43-30 30v68H60c-16.57 0-30 13.43-30 30v4c0 16.57 13.43 30 30 30h68v68c0 16.57 13.43 30 30 30h4c16.57 0 30-13.43 30-30v-68h68c16.57 0 30-13.43 30-30v-4c0-16.57-13.43-30-30-30h-68V60Z"
        fill="#fff"
        fillOpacity=".76"
      />
    </svg>
  );
}

const OPERATING_SYSTEMS: readonly OperatingSystemFamily[] = [
  { icon: <WindowsLogo />, name: "Windows" },
  { icon: siUbuntu, name: "Ubuntu" },
  { icon: siFedora, name: "Fedora" },
  { icon: siArchlinux, name: "Arch Linux" },
  { icon: <BazziteLogo />, name: "Bazzite" },
  { icon: siCachyos, name: "CachyOS" },
  { icon: siDebian, name: "Debian" },
  { icon: siLinuxmint, name: "Linux Mint" },
  { icon: siOpensuse, name: "openSUSE" },
  { icon: siManjaro, name: "Manjaro" },
  { icon: siPopos, name: "Pop!_OS" },
  { icon: siElementary, name: "elementary OS" },
  { icon: siZorin, name: "Zorin OS" },
  { icon: siKalilinux, name: "Kali Linux" },
  { icon: siNixos, name: "NixOS" },
  { icon: siGentoo, name: "Gentoo" },
  { icon: siAlmalinux, name: "AlmaLinux" },
  { icon: siRockylinux, name: "Rocky Linux" },
  { icon: siRedhat, name: "Red Hat" },
  { icon: siCentos, name: "CentOS Stream" },
  { icon: siEndeavouros, name: "EndeavourOS" },
  { icon: siGarudalinux, name: "Garuda Linux" },
  { icon: siMxlinux, name: "MX Linux" },
  { icon: siAlpinelinux, name: "Alpine Linux" },
  { icon: siVoidlinux, name: "Void Linux" },
  { icon: siSolus, name: "Solus" },
  { icon: siSlackware, name: "Slackware" },
  { icon: siTails, name: "Tails" },
  { icon: siQubesos, name: "Qubes OS" },
  { icon: siSteam, name: "SteamOS" },
  { icon: siArtixlinux, name: "Artix Linux" },
  { icon: siUbuntumate, name: "Ubuntu MATE" },
  { icon: siXubuntu, name: "Xubuntu" },
  { icon: siKde, name: "KDE neon" },
];

function OperatingSystemLogo({ icon }: Readonly<{ icon: ReactNode | SimpleIcon }>) {
  if (typeof icon !== "object" || icon === null || !("path" in icon)) return icon;

  const style = { color: `#${icon.hex}` } satisfies CSSProperties;
  return (
    <svg aria-hidden="true" style={style} viewBox="0 0 24 24">
      <path d={icon.path} fill="currentColor" />
    </svg>
  );
}

export function HomeOperatingSystemRail() {
  return (
    <section aria-labelledby="home-os-rail-title" className={styles.osSection}>
      <Container className={styles.osIntroduction} size="wide">
        <div>
          <p>Operating-System Landscape</p>
          <h2 id="home-os-rail-title">The familiar names, kept in one moving field.</h2>
        </div>
        <p className={styles.osScope}>
          Logo presence shows the wider source-family landscape. It is not a blanket compatibility
          or qualification claim.
        </p>
      </Container>

      <ScrollingRail className={styles.osRail} label="Operating system families" speed="leisurely">
        {OPERATING_SYSTEMS.map((operatingSystem) => (
          <li className={styles.osItem} key={operatingSystem.name}>
            <span className={styles.osLogo}>
              <OperatingSystemLogo icon={operatingSystem.icon} />
            </span>
            <strong>{operatingSystem.name}</strong>
          </li>
        ))}
      </ScrollingRail>
    </section>
  );
}
