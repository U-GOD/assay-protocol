import type { Metadata } from "next";
import { HookDetail } from "@/features/hooks/HookDetail";

export const metadata: Metadata = { title: "Hook" };

export default async function HookPage({ params }: { params: Promise<{ address: string }> }) {
  const { address } = await params;
  return <HookDetail address={address} />;
}
