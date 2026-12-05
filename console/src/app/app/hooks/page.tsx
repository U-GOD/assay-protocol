import type { Metadata } from "next";
import { HookList } from "@/features/hooks/HookList";

export const metadata: Metadata = { title: "Hooks" };

export default function HooksPage() {
  return <HookList />;
}
