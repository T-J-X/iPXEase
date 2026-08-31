"use client";

import type { ReactNode } from "react";
import { useFormStatus } from "react-dom";

import { PrimaryButton, SecondaryButton } from "@/components/ui/Button";

type AuthPendingButtonProps = {
  appearance?: "primary" | "secondary";
  children: ReactNode;
  pendingLabel: string;
};

export function AuthPendingButton({
  appearance = "primary",
  children,
  pendingLabel,
}: AuthPendingButtonProps) {
  const { pending } = useFormStatus();
  const Button = appearance === "primary" ? PrimaryButton : SecondaryButton;

  return (
    <Button type="submit" isPending={pending} pendingLabel={pendingLabel}>
      {children}
    </Button>
  );
}
