import markSvg from '@/assets/logo-mark.svg?raw';
import beatboxLogo from '@/assets/beatbox-logo.png';

// BeatBox's mark: the glossy logo PNG on tiles, and the clean wave SVG in currentColor when bare.
const markup = markSvg.replace(/width="\d+" height="\d+"/, 'width="100%" height="100%"');
const bareMarkup = markup
  .replace(/<rect[^>]*\/>/, '')
  .replace(/fill="#fff"/, 'fill="currentColor"')
  .replace(/viewBox="[^"]*"/, 'viewBox="17 17 74 74"');

export function LogoMark({ size = 20, className, bare = false }: { size?: number; className?: string; bare?: boolean }) {
  if (!bare) {
    return (
      <span aria-hidden="true" className={className} style={{ display: 'inline-flex', width: size, height: size }}>
        <img
          src={beatboxLogo}
          alt=""
          width={size}
          height={size}
          style={{ width: size, height: size, borderRadius: Math.max(4, Math.round(size * 0.22)), objectFit: 'cover' }}
        />
      </span>
    );
  }
  return (
    <span
      aria-hidden="true"
      className={className}
      style={{ display: 'inline-flex', width: size, height: size }}
      dangerouslySetInnerHTML={{ __html: bareMarkup }}
    />
  );
}
