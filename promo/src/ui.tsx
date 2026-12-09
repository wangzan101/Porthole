// 共用的画面元素：背景、字幕、Porthole 镜像窗口、虚构的手机界面、按键、通知。
// 手机里的内容全是虚构的示意界面（不用任何真实 App、真实聊天），只用来演示功能。
import React from "react";
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from "remotion";

export const FONT = '"PingFang SC", -apple-system, "SF Pro Display", "Helvetica Neue", sans-serif';
export const ACCENT = "#0A84FF";

// 竖屏还是横屏：同一套镜头两种排版。
export const useLayout = () => {
  const { width, height } = useVideoConfig();
  return { vertical: height > width, width, height };
};

// 0→1 的弹入进度，delay 单位是帧。
export const usePop = (delay = 0, damping = 14) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - delay, fps, config: { damping, mass: 0.7 } });
};

export const fade = (frame: number, start: number, length = 12) =>
  interpolate(frame, [start, start + length], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });

// 深色背景，两团柔和的光慢慢漂移。
export const Background: React.FC = () => {
  const frame = useCurrentFrame();
  const t = frame / 30;
  return (
    <AbsoluteFill style={{ background: "#08080A" }}>
      <AbsoluteFill
        style={{
          background: `radial-gradient(circle at ${30 + Math.sin(t * 0.4) * 8}% ${25 + Math.cos(t * 0.3) * 6}%, rgba(10,132,255,0.28), transparent 45%),
                       radial-gradient(circle at ${72 + Math.cos(t * 0.35) * 8}% ${78 + Math.sin(t * 0.25) * 6}%, rgba(155,89,255,0.22), transparent 45%)`,
        }}
      />
    </AbsoluteFill>
  );
};

// 镜头外壳：字幕 + 舞台。舞台按 1000×1300 设计，竖屏放在字幕下面，横屏缩小放在右边。
export const SceneFrame: React.FC<{ title: string; sub?: string; children: React.ReactNode }> = ({
  title,
  sub,
  children,
}) => {
  const frame = useCurrentFrame();
  const { vertical, width, height } = useLayout();
  const inT = fade(frame, 0, 10);
  const y = interpolate(inT, [0, 1], [30, 0]);
  const caption = (
    <div style={{ opacity: inT, transform: `translateY(${y}px)`, fontFamily: FONT, textAlign: vertical ? "center" : "left" }}>
      <div style={{ color: "white", fontSize: vertical ? 76 : 70, fontWeight: 700, lineHeight: 1.25, letterSpacing: 1 }}>
        {title}
      </div>
      {sub ? (
        <div style={{ color: "rgba(235,235,245,0.62)", fontSize: vertical ? 40 : 36, marginTop: 22, lineHeight: 1.4 }}>{sub}</div>
      ) : null}
    </div>
  );
  if (vertical) {
    return (
      <AbsoluteFill>
        <div style={{ position: "absolute", top: 170, left: 60, right: 60 }}>{caption}</div>
        <div style={{ position: "absolute", top: 540, left: (width - 1000) / 2, width: 1000, height: 1300 }}>{children}</div>
      </AbsoluteFill>
    );
  }
  const s = (height - 150) / 1300;
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 150, width: 820, top: 0, bottom: 0, display: "flex", alignItems: "center" }}>
        {caption}
      </div>
      <div
        style={{
          position: "absolute",
          left: width - 1000 * s - 140,
          top: 80,
          width: 1000,
          height: 1300,
          transform: `scale(${s})`,
          transformOrigin: "top left",
        }}
      >
        {children}
      </div>
    </AbsoluteFill>
  );
};

// ── Porthole 的镜像窗口 ────────────────────────────────────────────

const TrafficLights = () => (
  <div style={{ display: "flex", gap: 9 }}>
    {["#FF5F57", "#FEBC2E", "#28C840"].map((c) => (
      <div key={c} style={{ width: 14, height: 14, borderRadius: 7, background: c }} />
    ))}
  </div>
);

const NavGlyph: React.FC<{ kind: "back" | "home" | "recents" }> = ({ kind }) => (
  <svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="rgba(255,255,255,0.75)" strokeWidth="2">
    {kind === "back" && <path d="M14 4 L6 11 L14 18 Z" strokeLinejoin="round" />}
    {kind === "home" && <circle cx="11" cy="11" r="7" />}
    {kind === "recents" && <rect x="4.5" y="4.5" width="13" height="13" rx="2" />}
  </svg>
);

export const WifiGlyph: React.FC<{ size?: number; color?: string }> = ({ size = 20, color = "white" }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth="2.4" strokeLinecap="round">
    <path d="M2.5 9 C8 3.8 16 3.8 21.5 9" />
    <path d="M6 12.6 C9.5 9.4 14.5 9.4 18 12.6" />
    <path d="M9.4 16.1 C11 14.8 13 14.8 14.6 16.1" />
    <circle cx="12" cy="19.4" r="1.3" fill={color} stroke="none" />
  </svg>
);

export const MirrorWindow: React.FC<{
  name?: string;
  wifi?: boolean;
  width?: number;
  height?: number;
  children: React.ReactNode;
}> = ({ name = "我的手机", wifi = false, width = 560, height = 1180, children }) => (
  <div
    style={{
      width,
      height,
      borderRadius: 30,
      overflow: "hidden",
      background: "#1C1C1E",
      boxShadow: "0 40px 90px rgba(0,0,0,0.55), 0 0 0 1px rgba(255,255,255,0.12)",
      display: "flex",
      flexDirection: "column",
      fontFamily: FONT,
    }}
  >
    <div style={{ height: 58, display: "flex", alignItems: "center", padding: "0 20px", gap: 16, background: "#2C2C2E" }}>
      <TrafficLights />
      <div style={{ color: "rgba(255,255,255,0.9)", fontSize: 21, fontWeight: 600, display: "flex", alignItems: "center", gap: 8 }}>
        {name}
        {wifi ? <WifiGlyph size={18} color="rgba(255,255,255,0.85)" /> : null}
      </div>
      <div style={{ flex: 1 }} />
      <div style={{ display: "flex", gap: 18 }}>
        <NavGlyph kind="back" />
        <NavGlyph kind="home" />
        <NavGlyph kind="recents" />
      </div>
    </div>
    <div style={{ flex: 1, position: "relative", overflow: "hidden" }}>{children}</div>
  </div>
);

// ── 虚构的手机界面 ─────────────────────────────────────────────────

const StatusBar: React.FC<{ dark?: boolean }> = ({ dark = true }) => (
  <div
    style={{
      height: 44,
      display: "flex",
      alignItems: "center",
      padding: "0 26px",
      fontSize: 19,
      fontWeight: 600,
      color: dark ? "white" : "#111",
      fontFamily: FONT,
    }}
  >
    9:41
    <div style={{ flex: 1 }} />
    <div style={{ width: 30, height: 14, borderRadius: 4, border: `2px solid ${dark ? "white" : "#111"}`, padding: 1 }}>
      <div style={{ width: "78%", height: "100%", borderRadius: 2, background: dark ? "white" : "#111" }} />
    </div>
  </div>
);

const APP_COLORS = [
  ["#34C759", "#1E9E43"], ["#0A84FF", "#0060DF"], ["#FF9F0A", "#F27A00"], ["#FF375F", "#D70040"],
  ["#5E5CE6", "#3F3DBF"], ["#64D2FF", "#22A6E0"], ["#FFD60A", "#E5B800"], ["#BF5AF2", "#9333D0"],
  ["#30D158", "#18A63E"], ["#FF6B3D", "#E04A1A"], ["#40C8E0", "#1CA2BB"], ["#AC8E68", "#8A6E4C"],
];

// 主屏幕：渐变壁纸 + 一格格彩色图标（不放真实 App 的图标和名字）。
export const WALLPAPERS = {
  dusk: "linear-gradient(160deg, #2B2F77 0%, #6A3FA0 45%, #E0679A 100%)",
  ocean: "linear-gradient(160deg, #0B3D5C 0%, #11799A 50%, #6FE3C8 100%)",
};

export const HomeScreen: React.FC<{ appear?: number; wallpaper?: string }> = ({ appear = 1, wallpaper = WALLPAPERS.dusk }) => (
  <AbsoluteFill style={{ background: wallpaper }}>
    <StatusBar />
    <div style={{ color: "white", fontFamily: FONT, textAlign: "center", marginTop: 70 }}>
      <div style={{ fontSize: 96, fontWeight: 300, letterSpacing: 2 }}>9:41</div>
      <div style={{ fontSize: 24, opacity: 0.85 }}>12月8日 星期二</div>
    </div>
    <div
      style={{
        position: "absolute",
        left: 44,
        right: 44,
        bottom: 150,
        display: "grid",
        gridTemplateColumns: "repeat(4, 1fr)",
        rowGap: 34,
        justifyItems: "center",
      }}
    >
      {APP_COLORS.map(([a, b], i) => {
        const k = Math.min(1, Math.max(0, appear * 14 - i));
        return (
          <div
            key={i}
            style={{
              width: 86,
              height: 86,
              borderRadius: 22,
              background: `linear-gradient(145deg, ${a}, ${b})`,
              transform: `scale(${0.6 + 0.4 * k})`,
              opacity: k,
              boxShadow: "0 6px 14px rgba(0,0,0,0.18)",
            }}
          />
        );
      })}
    </div>
    <div style={{ position: "absolute", bottom: 26, left: "50%", width: 150, height: 6, marginLeft: -75, borderRadius: 3, background: "rgba(255,255,255,0.7)" }} />
  </AbsoluteFill>
);

export type Bubble = { me: boolean; text: string; at?: number };

// 聊天界面：对话气泡 + 底部输入框。typed 是输入框里正在打的字。
export const ChatScreen: React.FC<{ bubbles: Bubble[]; typed: string; caret?: boolean }> = ({ bubbles, typed, caret = true }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return (
    <AbsoluteFill style={{ background: "#F2F2F7", fontFamily: FONT }}>
      <div style={{ background: "#FFFFFF" }}>
        <StatusBar dark={false} />
        <div style={{ height: 74, display: "flex", alignItems: "center", gap: 16, padding: "0 24px", borderBottom: "1px solid #E5E5EA" }}>
          <div style={{ width: 48, height: 48, borderRadius: 24, background: "linear-gradient(145deg,#FF9F0A,#FF375F)" }} />
          <div>
            <div style={{ fontSize: 24, fontWeight: 600, color: "#111" }}>小林</div>
            <div style={{ fontSize: 17, color: "#8E8E93" }}>在线</div>
          </div>
        </div>
      </div>
      <div style={{ padding: "26px 22px", display: "flex", flexDirection: "column", gap: 16 }}>
        {bubbles.map((b, i) => {
          const p = b.at === undefined ? 1 : spring({ frame: frame - b.at, fps, config: { damping: 14 } });
          if (p <= 0.001) return null;
          return (
            <div
              key={i}
              style={{
                alignSelf: b.me ? "flex-end" : "flex-start",
                maxWidth: "78%",
                background: b.me ? ACCENT : "#FFFFFF",
                color: b.me ? "white" : "#111",
                fontSize: 25,
                lineHeight: 1.4,
                padding: "14px 20px",
                borderRadius: 24,
                boxShadow: b.me ? "none" : "0 1px 2px rgba(0,0,0,0.08)",
                opacity: p,
                transform: `translateY(${(1 - p) * 20}px) scale(${0.9 + 0.1 * p})`,
                transformOrigin: b.me ? "right bottom" : "left bottom",
              }}
            >
              {b.text}
            </div>
          );
        })}
      </div>
      <div
        style={{
          position: "absolute",
          left: 0,
          right: 0,
          bottom: 0,
          padding: "16px 18px 34px",
          background: "#FFFFFF",
          borderTop: "1px solid #E5E5EA",
          display: "flex",
          gap: 14,
          alignItems: "center",
        }}
      >
        <div
          style={{
            flex: 1,
            minHeight: 58,
            borderRadius: 29,
            background: "#F2F2F7",
            display: "flex",
            alignItems: "center",
            padding: "0 22px",
            fontSize: 25,
            color: typed ? "#111" : "#AEAEB2",
          }}
        >
          {typed || "发消息…"}
          {caret && typed !== undefined ? (
            <span style={{ width: 3, height: 30, background: ACCENT, marginLeft: 2, opacity: Math.floor(frame / 15) % 2 ? 1 : 0 }} />
          ) : null}
        </div>
        <div style={{ width: 58, height: 58, borderRadius: 29, background: typed ? ACCENT : "#C7C7CC", display: "flex", alignItems: "center", justifyContent: "center" }}>
          <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="white" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round">
            <path d="M12 19 V5 M5.5 11.5 L12 5 L18.5 11.5" />
          </svg>
        </div>
      </div>
    </AbsoluteFill>
  );
};

// ── 按键、通知 ─────────────────────────────────────────────────────

export const Keycap: React.FC<{ label: string; pressed?: number; wide?: number }> = ({ label, pressed = 0, wide = 1 }) => (
  <div
    style={{
      minWidth: 92 * wide,
      height: 92,
      padding: "0 18px",
      borderRadius: 18,
      background: pressed > 0.5 ? "#3A3A3C" : "#2C2C2E",
      color: "white",
      fontFamily: FONT,
      fontSize: 40,
      fontWeight: 500,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      boxShadow: `0 ${8 - pressed * 6}px 0 #111113, 0 0 0 1px rgba(255,255,255,0.14)${pressed > 0.5 ? `, 0 0 28px rgba(10,132,255,0.55)` : ""}`,
      transform: `translateY(${pressed * 6}px)`,
    }}
  >
    {label}
  </div>
);

// macOS 风格的通知横幅。
export const Toast: React.FC<{ title: string; body: string; icon?: React.ReactNode; progress: number }> = ({
  title,
  body,
  icon,
  progress,
}) => (
  <div
    style={{
      width: 640,
      padding: "22px 26px",
      borderRadius: 26,
      background: "rgba(44,44,46,0.92)",
      boxShadow: "0 20px 50px rgba(0,0,0,0.5), 0 0 0 1px rgba(255,255,255,0.12)",
      display: "flex",
      gap: 20,
      alignItems: "center",
      fontFamily: FONT,
      opacity: progress,
      transform: `translateY(${(1 - progress) * -40}px) scale(${0.94 + 0.06 * progress})`,
    }}
  >
    {icon}
    <div>
      <div style={{ color: "white", fontSize: 26, fontWeight: 600 }}>{title}</div>
      <div style={{ color: "rgba(235,235,245,0.7)", fontSize: 23, marginTop: 4 }}>{body}</div>
    </div>
  </div>
);
