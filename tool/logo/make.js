// Vẽ logo và xuất mọi cỡ: node make.js <thư mục gốc dự án>
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const root = path.resolve(process.argv[2]);
const defs = `<defs>
<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FCE88A"/><stop offset=".45" stop-color="#F5D03C"/><stop offset="1" stop-color="#D99A1C"/></linearGradient>
<radialGradient id="glow" cx=".5" cy=".3" r=".6"><stop offset="0" stop-color="#fff" stop-opacity=".22"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<linearGradient id="pl" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#fff"/><stop offset=".72" stop-color="#FBF6E4"/><stop offset="1" stop-color="#E6D9AE"/></linearGradient>
<linearGradient id="pr" x1="1" y1="0" x2="0" y2="0"><stop offset="0" stop-color="#fff"/><stop offset=".8" stop-color="#FCF8EA"/><stop offset="1" stop-color="#F1E7C6"/></linearGradient>
<radialGradient id="iris" cx=".5" cy=".42" r=".6"><stop offset="0" stop-color="#8A7D22"/><stop offset=".62" stop-color="#4A4415"/><stop offset="1" stop-color="#1B1B1D"/></radialGradient>
<filter id="sh" x="-30%" y="-30%" width="160%" height="170%"><feDropShadow dx="0" dy="16" stdDeviation="20" flood-color="#3A2C00" flood-opacity=".34"/></filter></defs>`;
const bg = `<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/>`;
// Sách mở: hai trang cong, mép trang sau lộ ra bên dưới. Mắt nằm trên sách.
const mark = `
<g filter="url(#sh)">
<path d="M512 846 C430 790 300 776 184 804 Q164 808 164 788 V536 Q164 516 184 511 C300 484 430 498 512 556 C594 498 724 484 840 511 Q860 516 860 536 V788 Q860 808 840 804 C724 776 594 790 512 846Z" fill="#1B1B1D"/>
<path d="M512 806 C436 748 326 734 220 756 Q204 759 204 742 V492 Q204 474 221 470 C326 446 436 462 512 520Z" fill="url(#pl)"/>
<path d="M512 806 C588 748 698 734 804 756 Q820 759 820 742 V492 Q820 474 803 470 C698 446 588 462 512 520Z" fill="url(#pr)"/>
</g>
<g fill="none" stroke="#C9B874" stroke-width="15" stroke-linecap="round" opacity=".75"><path d="M268 556 C330 546 396 556 450 584M268 622 C330 612 396 622 450 650M756 556 C694 546 628 556 574 584M756 622 C694 612 628 622 574 650"/></g>
<g filter="url(#sh)"><path d="M278 312 C348 202 430 158 512 158 C594 158 676 202 746 312 C676 402 594 440 512 440 C430 440 348 402 278 312Z" fill="#fff" stroke="#1B1B1D" stroke-width="30" stroke-linejoin="round"/></g>
<circle cx="512" cy="300" r="106" fill="url(#iris)"/><circle cx="512" cy="300" r="50" fill="#1B1B1D"/><circle cx="550" cy="262" r="24" fill="#fff"/><circle cx="478" cy="336" r="11" fill="#fff" opacity=".8"/>`;
const svg = (inner, clip = '') => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">${defs}${clip ? `<clipPath id="c"><rect width="1024" height="1024" rx="${clip}"/></clipPath><g clip-path="url(#c)">${inner}</g>` : inner}</svg>`;
const files = {
  square: svg(bg + mark), rounded: svg(bg + mark, '230'), round: svg(bg + `<g transform="translate(92 92) scale(.82)">${mark}</g>`, '512'),
  back: svg(bg), front: svg(`<g transform="translate(205 205) scale(.6)">${mark}</g>`),
};
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ deviceScaleFactor: 1 });
  const out = async (kind, px, file, opaque) => {
    await pg.setViewportSize({ width: px, height: px });
    await pg.setContent(`<style>*{margin:0}svg{display:block;width:${px}px;height:${px}px}</style>${files[kind]}`);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    await pg.screenshot({ path: file, omitBackground: !opaque });
  };
  fs.writeFileSync(path.join(root, 'tool/logo/logo.svg'), files.rounded);
  await out('rounded', 512, path.join(root, 'assets/logo.png'));
  const res = path.join(root, 'android/app/src/main/res');
  for (const [d, k] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
    await out('rounded', 48 * k, `${res}/mipmap-${d}/ic_launcher.png`);
    await out('round', 48 * k, `${res}/mipmap-${d}/ic_launcher_round.png`);
    await out('front', 108 * k, `${res}/mipmap-${d}/ic_launcher_foreground.png`);
    await out('back', 108 * k, `${res}/mipmap-${d}/ic_launcher_background.png`, true);
  }
  const set = path.join(root, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
  for (const im of JSON.parse(fs.readFileSync(`${set}/Contents.json`)).images)
    if (im.filename) await out('square', Math.round(parseFloat(im.size) * parseFloat(im.scale)), `${set}/${im.filename}`, true);
  await b.close();
})();
