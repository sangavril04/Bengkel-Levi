const puppeteer = require('puppeteer');

async function measure() {
    const widths = [360, 390, 412, 1366];
    const results = {};
    
    const browser = await puppeteer.launch({ headless: true });
    const page = await browser.newPage();
    await page.goto('http://localhost:8768/', { waitUntil: 'networkidle0' });
    
    for (const w of widths) {
        await page.setViewport({ width: w, height: 800 });
        await page.waitForTimeout(200);
        
        const metrics = await page.evaluate(() => {
            const doc = document.documentElement;
            const scrollW = doc.scrollWidth;
            const innerW = window.innerWidth;
            const bodyScrollW = document.body.scrollWidth;
            
            const overflow = [];
            document.querySelectorAll('*').forEach(el => {
                const rect = el.getBoundingClientRect();
                if (rect.right > window.innerWidth + 1) {
                    overflow.push({
                        tag: el.tagName.toLowerCase(),
                        class: el.className,
                        id: el.id,
                        right: Math.round(rect.right),
                        width: Math.round(rect.width)
                    });
                }
            });
            
            return {scrollWidth: scrollW, innerWidth: innerW, bodyScrollWidth: bodyScrollW, overflow: overflow};
        });
        
        results[w] = metrics;
        console.log(`Width ${w}px: scrollWidth=${metrics.scrollWidth}, innerWidth=${metrics.innerWidth}, bodyScrollWidth=${metrics.bodyScrollWidth}`);
        if (metrics.overflow.length > 0) {
            console.log(`  Overflow elements: ${metrics.overflow.length}`);
            for (const o of metrics.overflow.slice(0, 5)) {
                console.log(`    ${o.tag}.${o.class}#${o.id} right=${o.right} width=${o.width}`);
            }
        } else {
            console.log('  No overflow elements');
        }
    }
    
    await browser.close();
    
    console.log('\n=== SUMMARY ===');
    for (const w of widths) {
        const m = results[w];
        const status = m.scrollWidth === m.innerWidth ? 'OK' : 'OVERFLOW';
        console.log(`${w}px: ${status} (scroll=${m.scrollWidth}, inner=${m.innerWidth})`);
    }
}

measure().catch(console.error);
