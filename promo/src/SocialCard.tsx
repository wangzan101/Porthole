// GitHub 仓库的分享封面（Settings › Social preview），1280×640。
// 浅色、干净：左边图标、名字、一句话介绍和三个大白话卖点，右边是 README 里那张桌面实拍图（完整显示，不裁切）。
import React from "react";
import { AbsoluteFill, Img, staticFile } from "remotion";
import { FONT } from "./ui";

const pill: React.CSSProperties = {
  padding: "9px 18px",
  whiteSpace: "nowrap",
  borderRadius: 999,
  background: "rgba(255,255,255,0.85)",
  border: "1px solid rgba(0,0,0,0.06)",
  boxShadow: "0 4px 14px rgba(40,60,120,0.08)",
  color: "#1D1D1F",
  fontSize: 20,
  fontWeight: 500,
};

export const SocialCard: React.FC = () => (
  <AbsoluteFill style={{ fontFamily: FONT, background: "linear-gradient(135deg, #F7F9FF 0%, #EEF3FF 50%, #F5EFFF 100%)" }}>
    {/* 两团很淡的彩色光，让底色不呆板 */}
    <AbsoluteFill
      style={{
        background:
          "radial-gradient(circle at 18% 20%, rgba(10,132,255,0.16), transparent 40%), radial-gradient(circle at 85% 85%, rgba(175,82,222,0.14), transparent 42%)",
      }}
    />
    {/* 实拍图：完整显示，白色细边 + 柔和投影 */}
    <div
      style={{
        position: "absolute",
        left: 600,
        top: 139,
        width: 616,
        height: 346,
        padding: 8,
        boxSizing: "content-box",
        borderRadius: 20,
        background: "white",
        boxShadow: "0 30px 70px rgba(30,50,110,0.22), 0 6px 18px rgba(30,50,110,0.10)",
      }}
    >
      <Img src={staticFile("hero.jpg")} style={{ width: 616, height: 346, borderRadius: 13, display: "block" }} />
    </div>
    <div style={{ position: "absolute", left: 72, top: 0, bottom: 0, width: 500, display: "flex", flexDirection: "column", justifyContent: "center" }}>
      <Img src={staticFile("icon.png")} style={{ width: 100, height: 100, marginLeft: -6, filter: "drop-shadow(0 12px 24px rgba(30,50,110,0.25))" }} />
      <div style={{ color: "#1D1D1F", fontSize: 76, fontWeight: 800, letterSpacing: 0.5, marginTop: 18, lineHeight: 1 }}>Porthole</div>
      <div style={{ color: "#1D1D1F", fontSize: 32, fontWeight: 600, marginTop: 22, lineHeight: 1.4 }}>
        苹果的 iPhone 镜像，
        <br />
        安卓手机也能用上
      </div>
      <div style={{ color: "#6E6E73", fontSize: 22, marginTop: 12 }}>在 Mac 上直接用你的安卓手机</div>
      <div style={{ display: "flex", gap: 10, marginTop: 30 }}>
        <div style={pill}>免费开源</div>
        <div style={pill}>iPhone 镜像原生体验</div>
        <div style={pill}>多设备支持</div>
      </div>
    </div>
  </AbsoluteFill>
);
