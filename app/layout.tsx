import type { Metadata } from "next";
import "./globals.css";
export const metadata: Metadata = { title: "FoodRescue — Good food, somewhere to go", description: "A trusted network moving surplus food to communities that need it." };
export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) { return <html lang="en"><body>{children}</body></html>; }
