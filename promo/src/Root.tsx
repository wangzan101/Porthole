import React from "react";
import { Composition, Still } from "remotion";
import { Promo, TOTAL_FRAMES } from "./Promo";
import { SocialCard } from "./SocialCard";

// 竖屏给小红书、抖音、视频号；横屏给 B 站、X、即刻。
export const Root: React.FC = () => (
  <>
    <Composition id="PromoVertical" component={Promo} durationInFrames={TOTAL_FRAMES} fps={30} width={1080} height={1920} />
    <Composition id="PromoLandscape" component={Promo} durationInFrames={TOTAL_FRAMES} fps={30} width={1920} height={1080} />
    {/* GitHub 分享封面：npx remotion still SocialCard out/social-preview.png */}
    <Still id="SocialCard" component={SocialCard} width={1280} height={640} />
  </>
);
