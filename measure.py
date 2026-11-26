import asyncio
from playwright.async_api import async_playwright

async def measure():
    widths = [360, 390, 412, 1366]
    results = {}
    
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True)
        page = await browser.new_page()
        await page.goto('http://localhost:8768/')
        
        for w in widths:
            await page.set_viewport_size({'width': w, 'height': 800})
            await page.wait_for_timeout(200)
            
            metrics = await page.evaluate('''() => {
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
            }''')
            
            results[w] = metrics
            print(f'Width {w}px: scrollWidth={metrics["scrollWidth"]}, innerWidth={metrics["innerWidth"]}, bodyScrollWidth={metrics["bodyScrollWidth"]}')
            if metrics['overflow']:
                print(f'  Overflow elements: {len(metrics["overflow"])}')
                for o in metrics['overflow'][:5]:
                    print(f'    {o["tag"]}.{o["class"]}#{o["id"]} right={o["right"]} width={o["width"]}')
            else:
                print('  No overflow elements')
        
        await browser.close()
    
    print('\n=== SUMMARY ===')
    for w in widths:
        m = results[w]
        status = 'OK' if m['scrollWidth'] == m['innerWidth'] else 'OVERFLOW'
        print(f'{w}px: {status} (scroll={m["scrollWidth"]}, inner={m["innerWidth"]})')

asyncio.run(measure())
