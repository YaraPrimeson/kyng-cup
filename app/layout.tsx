import { sportCopy } from "@/lib/sports";
import type { Metadata } from "next";
import { Lora } from "next/font/google";
import { LanguageProvider } from "./i18n";
import SiteHeader from "./site-header";
import SiteUtilities from "./site-utilities";
import Analytics from "./analytics";
import "./globals.css";

const lora = Lora({
  subsets: ["latin", "cyrillic"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-lora",
  display: "swap",
});

export const metadata: Metadata = {
  metadataBase: new URL("https://kyngcup.com"),
  title: "KYNG CUP — More Than a Game",
  description: sportCopy("International tennis and padel tournaments built around competition, atmosphere and community.", "International padel tournaments built around competition, atmosphere and community."),
  icons: { icon: "/favicon.png", shortcut: "/favicon.png", apple: "/favicon.png" },
  alternates: { canonical: "/" },
  openGraph: {
    title: "KYNG CUP — More Than a Game",
    description: sportCopy("International tennis and padel tournaments built around competition, atmosphere and community.", "International padel tournaments built around competition, atmosphere and community."),
    type: "website",
    images: [{ url: "/og.png?v=kyng-logo-20261201", width: 1732, height: 908, alt: "KYNG CUP — More Than a Game" }],
  },
  twitter: {
    card: "summary_large_image",
    title: "KYNG CUP — More Than a Game",
    description: sportCopy("International tennis and padel tournaments built around competition, atmosphere and community.", "International padel tournaments built around competition, atmosphere and community."),
    images: ["/og.png?v=kyng-logo-20261201"],
  },
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body className={lora.variable}>
        <LanguageProvider>
          <Analytics />
          <SiteHeader />
          {children}
          <SiteUtilities />
        </LanguageProvider>
      </body>
    </html>
  );
}
