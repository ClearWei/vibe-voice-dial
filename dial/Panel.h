#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

static NSArray *names,*colors,*icons;
static NSPanel *panel;
static NSString *message;
static State state;

// Smooth Apple Dock magnification + Zero-Readback 60fps Pure-GPU CAMetalLayer Siri Fluid Cloud.
// Animation timer runs ONLY while dial is visible -> 0.0% idle CPU & 0.0% idle GPU.
static double animPos=0,animOpen=1,fluidTime=2.2,lastFrameTime=0;
static BOOL animInit=NO,overlayDirty=YES;
static NSTimer *animTimer;
static int au05BatteryPct=-1;
static BOOL au05Charging=NO;

typedef struct {
    float time;
    float selAngle;
    float openAmt;
    float pad0;
    float accentR,accentG,accentB,pad1;
} CloudUniforms;

static id<MTLDevice> gMtlDev;
static id<MTLCommandQueue> gMtlQueue;
static id<MTLRenderPipelineState> gMtlPipe;
static id<MTLTexture> gOffscreenTex;
static void *gPixelBuf;
static const int kTexSize=580;

static NSString *const kFluidShaderMSL = @
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct Uniforms {\n"
"    float time;\n"
"    float selAngle;\n"
"    float openAmt;\n"
"    float pad0;\n"
"    float accentR, accentG, accentB, pad1;\n"
"};\n"
"struct VOut { float4 pos [[position]]; float2 uv; };\n"
"vertex VOut vs_main(uint vid [[vertex_id]]) {\n"
"    float2 pts[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };\n"
"    VOut o;\n"
"    o.pos = float4(pts[vid], 0.0, 1.0);\n"
"    o.uv = pts[vid] * 0.5 + 0.5;\n"
"    return o;\n"
"}\n"
"float hash21(float2 p) {\n"
"    p = fract(p * float2(127.1, 311.7));\n"
"    p += dot(p, p + 34.53);\n"
"    return fract(p.x * p.y);\n"
"}\n"
"float vnoise(float2 p) {\n"
"    float2 i = floor(p), f = fract(p);\n"
"    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);\n"
"    return mix(mix(hash21(i), hash21(i + float2(1,0)), u.x),\n"
"               mix(hash21(i + float2(0,1)), hash21(i + float2(1,1)), u.x), u.y);\n"
"}\n"
"float fbm(float2 p) {\n"
"    float v = 0.0, amp = 0.56;\n"
"    float2x2 rot = float2x2(0.80, -0.60, 0.60, 0.80);\n"
"    for (int i = 0; i < 4; i++) {\n"
"        v += amp * vnoise(p);\n"
"        p = rot * p * 1.88 + float2(1.9, 7.4);\n"
"        amp *= 0.42;\n"
"    }\n"
"    return v;\n"
"}\n"
"float2 rot2(float2 p, float a) {\n"
"    float c = cos(a), s = sin(a);\n"
"    return float2(p.x * c - p.y * s, p.x * s + p.y * c);\n"
"}\n"
"fragment float4 fs_main(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {\n"
"    float openSc = 0.88 + 0.12 * clamp(u.openAmt, 0.0, 1.0);\n"
"    float2 p = (in.uv * 2.0 - 1.0) / openSc;\n"
"    float r = length(p);\n"
"    if (r >= 1.02) return float4(0.0);\n"
"    float t = u.time;\n"
"\n"
"    // Virtual 3D spherical projection for genuine Siri orb depth & lush volumetric curvature\n"
"    float rClamped = min(r, 0.999);\n"
"    float z = sqrt(max(0.0, 1.0 - rClamped * rClamped));\n"
"    float2 sp = p * (0.82 + 0.36 * (1.0 - z));\n"
"\n"
"    // Smooth, silky, multi-layered domain-warped fluid velocity fields\n"
"    float2 sp1 = rot2(sp, t * 0.11);\n"
"    float2 sp2 = rot2(sp, -t * 0.09 + 1.4);\n"
"    float2 q = float2(\n"
"        fbm(sp1 * 1.45 + float2(t * 0.18, -t * 0.14)),\n"
"        fbm(sp2 * 1.45 + float2(-t * 0.15 + 4.3, t * 0.17 + 1.7))\n"
"    );\n"
"    float2 w = float2(\n"
"        fbm(sp * 1.85 + 1.65 * q + float2(t * 0.12 + 2.1, -t * 0.10 + 6.8)),\n"
"        fbm(sp * 1.85 + 1.65 * q + float2(-t * 0.13 + 7.5, t * 0.14 + 3.1))\n"
"    );\n"
"    float silkA = fbm(sp1 * 1.75 + 2.15 * w);\n"
"    float silkB = fbm(sp2 * 2.10 - 1.80 * q + float2(-t * 0.14, t * 0.11));\n"
"    float silkC = fbm(sp  * 2.55 + 1.35 * (w - q) + float2(t * 0.16, t * 0.09));\n"
"\n"
"    // Organic amorphous cloud perimeter (breathing fluid edge, zero hard geometry)\n"
"    float edgeFlow = (q.x - 0.5) * 0.17 + (w.y - 0.5) * 0.11 + (silkA - 0.5) * 0.07;\n"
"    float er = r + edgeFlow;\n"
"\n"
"    float coreDensity = smoothstep(0.76, 0.0, er);\n"
"    float bodyDensity = smoothstep(0.92, 0.34, er);\n"
"    float outerWisp   = smoothstep(0.99, 0.48, er) * smoothstep(0.24, 0.76, silkA);\n"
"\n"
"    // Refined Cupertino Apple Intelligence / Siri luxury palette\n"
"    float3 deepVelvet = float3(0.016, 0.022, 0.056);\n"
"    float3 midnight   = float3(0.032, 0.052, 0.145);\n"
"    float3 sapphire   = float3(0.14, 0.42, 1.00);\n"
"    float3 aqua       = float3(0.18, 0.84, 1.00);\n"
"    float3 iris       = float3(0.50, 0.30, 0.98);\n"
"    float3 orchid     = float3(0.86, 0.34, 0.74);\n"
"    float3 pearl      = float3(0.94, 0.97, 1.00);\n"
"    float3 accent     = float3(u.accentR, u.accentG, u.accentB);\n"
"\n"
"    float petal1  = pow(clamp(1.0 - abs(silkA - 0.50) * 4.2, 0.0, 1.0), 2.2);\n"
"    float petal2  = pow(clamp(1.0 - abs(silkB - 0.49) * 4.0, 0.0, 1.0), 2.4);\n"
"    float petal3  = pow(clamp(1.0 - abs(silkC - 0.52) * 3.8, 0.0, 1.0), 2.6);\n"
"    float caustic = pow(clamp(1.0 - abs(silkA - silkB) * 3.6, 0.0, 1.0), 2.5);\n"
"    float rim3D   = pow(1.0 - z, 1.65) * smoothstep(0.98, 0.52, er);\n"
"\n"
"    float3 col = mix(midnight, deepVelvet, coreDensity * 0.78);\n"
"    float shellBand = smoothstep(0.12, 0.56, r) * smoothstep(0.97, 0.46, er);\n"
"\n"
"    col = mix(col, sapphire, smoothstep(0.26, 0.78, q.x) * (0.48 + 0.32 * shellBand));\n"
"    col = mix(col, iris,     smoothstep(0.30, 0.80, q.y) * (0.45 + 0.35 * shellBand));\n"
"\n"
"    col += aqua   * petal1 * (0.22 + 0.62 * shellBand);\n"
"    col += iris   * petal2 * (0.20 + 0.55 * shellBand);\n"
"    col += orchid * petal3 * (0.14 + 0.44 * shellBand) * smoothstep(0.30, 0.82, w.x);\n"
"\n"
"    float innerVeil = caustic * (0.32 + 0.45 * coreDensity);\n"
"    col += mix(sapphire, pearl, 0.55) * innerVeil * 0.36;\n"
"    col += pearl * caustic * shellBand * 0.42;\n"
"    col += mix(aqua, iris, q.y) * rim3D * 0.28;\n"
"\n"
"    // Magnetic fluid light pool locked directly behind the currently selected icon\n"
"    float2 selDir = float2(cos(u.selAngle), sin(u.selAngle));\n"
"    float2 selPos = selDir * 0.60;\n"
"    float selGlow = exp(-dot(p - selPos, p - selPos) * 4.4);\n"
"    col += accent * selGlow * (0.46 + 0.40 * silkA);\n"
"    col += mix(accent, pearl, 0.62) * petal1 * selGlow * 0.38;\n"
"\n"
"    float textCradle = smoothstep(0.42, 0.0, r);\n"
"    col = mix(col, deepVelvet * 0.95 + mix(sapphire, accent, 0.5) * 0.14, textCradle * 0.62);\n"
"\n"
"    float3 auroraEdge = mix(mix(sapphire, iris, q.y), mix(aqua, accent, 0.45), silkA);\n"
"    col = mix(col, auroraEdge * 1.15, smoothstep(0.64, 0.95, r) * 0.64);\n"
"\n"
"    float alpha = clamp(coreDensity * 0.42 + bodyDensity * 0.84 + outerWisp * 0.22 + selGlow * 0.22 * smoothstep(1.0, 0.54, r), 0.0, 0.985);\n"
"    alpha *= smoothstep(0.995, 0.81, r);\n"
"    alpha *= (0.20 + 0.80 * u.openAmt);\n"
"\n"
"    float3 tone = col / (1.0 + col * 0.28);\n"
"    tone = clamp(tone * 1.12, 0.0, 1.0);\n"
"    return float4(tone * alpha, alpha);\n"
"}\n";

static BOOL initMetalCore(void){
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gMtlDev=MTLCreateSystemDefaultDevice();
        if(!gMtlDev)return;
        gMtlQueue=[gMtlDev newCommandQueue];
        NSError *err=nil;
        id<MTLLibrary> lib=[gMtlDev newLibraryWithSource:kFluidShaderMSL options:nil error:&err];
        if(!lib)return;
        MTLRenderPipelineDescriptor *pd=[MTLRenderPipelineDescriptor new];
        pd.vertexFunction=[lib newFunctionWithName:@"vs_main"];
        pd.fragmentFunction=[lib newFunctionWithName:@"fs_main"];
        pd.colorAttachments[0].pixelFormat=MTLPixelFormatBGRA8Unorm;
        gMtlPipe=[gMtlDev newRenderPipelineStateWithDescriptor:pd error:&err];
    });
    return gMtlPipe!=nil;
}

static BOOL initMetalOffscreen(void){
    if(!initMetalCore())return NO;
    if(gOffscreenTex&&gPixelBuf)return YES;
    MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:kTexSize height:kTexSize mipmapped:NO];
    td.usage=MTLTextureUsageRenderTarget;
    td.storageMode=MTLStorageModeShared;
    gOffscreenTex=[gMtlDev newTextureWithDescriptor:td];
    gPixelBuf=malloc((size_t)kTexSize*kTexSize*4);
    return gOffscreenTex&&gPixelBuf;
}

// Offscreen fallback used ONLY by `--preview` PNG rendering.
static CGImageRef renderFluidCloudImage(float time,float selAngle,float openAmt,CGFloat ar,CGFloat ag,CGFloat ab){
    if(!initMetalOffscreen())return NULL;
    CloudUniforms u={time,selAngle,openAmt,0,(float)ar,(float)ag,(float)ab,0};
    id<MTLCommandBuffer> cb=[gMtlQueue commandBuffer];
    MTLRenderPassDescriptor *rp=[MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture=gOffscreenTex;
    rp.colorAttachments[0].loadAction=MTLLoadActionClear;
    rp.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
    rp.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc=[cb renderCommandEncoderWithDescriptor:rp];
    [enc setRenderPipelineState:gMtlPipe];
    [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    [gOffscreenTex getBytes:gPixelBuf bytesPerRow:kTexSize*4 fromRegion:MTLRegionMake2D(0,0,kTexSize,kTexSize) mipmapLevel:0];
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef bmp=CGBitmapContextCreate(gPixelBuf,kTexSize,kTexSize,8,kTexSize*4,cs,kCGImageAlphaPremultipliedFirst|kCGBitmapByteOrder32Little);
    CGImageRef img=CGBitmapContextCreateImage(bmp);
    CGContextRelease(bmp);
    CGColorSpaceRelease(cs);
    return img;
}

static void label(NSString *str,CGFloat y,CGFloat x,CGFloat size,NSColor *color,CGFloat weight){
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],NSForegroundColorAttributeName:color};
    NSSize s=[str sizeWithAttributes:attrs];
    [str drawAtPoint:NSMakePoint(x-s.width/2,y-s.height/2) withAttributes:attrs];
}
static NSRect disk(double x,double y,double r){return NSMakeRect(x-r,y-r,2*r,2*r);}
static void drawSoftGlow(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat r,CGFloat cr,CGFloat cg,CGFloat cb,CGFloat alpha){
    if(alpha<=0.002||r<=1)return;
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGFloat comps[]={cr,cg,cb,alpha, cr,cg,cb,alpha*0.48, cr,cg,cb,alpha*0.12, cr,cg,cb,0.0};
    CGFloat locs[]={0.0,0.36,0.70,1.0};
    CGGradientRef grad=CGGradientCreateWithColorComponents(cs,comps,locs,4);
    CGContextDrawRadialGradient(ctx,grad,CGPointMake(x,y),0,CGPointMake(x,y),r,0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
}
static void geminiSparkle(double x,double y,double r,NSColor *color){
    NSBezierPath *p=[NSBezierPath bezierPath];
    double c=r*0.20;
    [p moveToPoint:NSMakePoint(x,y+r)];
    [p curveToPoint:NSMakePoint(x+r,y) controlPoint1:NSMakePoint(x+c*0.5,y+c) controlPoint2:NSMakePoint(x+c,y+c*0.5)];
    [p curveToPoint:NSMakePoint(x,y-r) controlPoint1:NSMakePoint(x+c,y-c*0.5) controlPoint2:NSMakePoint(x+c*0.5,y-c)];
    [p curveToPoint:NSMakePoint(x-r,y) controlPoint1:NSMakePoint(x-c*0.5,y-c) controlPoint2:NSMakePoint(x-c,y-c*0.5)];
    [p curveToPoint:NSMakePoint(x,y+r) controlPoint1:NSMakePoint(x-c,y+c*0.5) controlPoint2:NSMakePoint(x-c*0.5,y+c)];
    [p closePath];
    [color setFill];[p fill];
}
static double wrapDist(double a,double b,double n){
    return fmod(a-b+n*1.5,n)-n*0.5;
}
static void rgbOf(NSColor *c,CGFloat *r,CGFloat *g,CGFloat *b){
    NSColor *s=[c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    *r=s.redComponent;*g=s.greenComponent;*b=s.blueComponent;
}

static void drawDialForeground(NSRect bounds,BOOL drawOffscreenCloud){
    NSColor *white=NSColor.whiteColor,*accent=colors[state.selected];
    CGFloat ar=0.35,ag=0.65,ab=1.0;
    rgbOf(accent,&ar,&ag,&ab);
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;

    if(!state.visible){
        NSRect b=NSInsetRect(bounds,6,4);
        CGContextSaveGState(ctx);
        drawSoftGlow(ctx,NSMidX(b),NSMidY(b),b.size.width*0.42,ar,ag,ab,0.22);
        NSBezierPath *pill=[NSBezierPath bezierPathWithRoundedRect:b xRadius:22 yRadius:22];
        NSGradient *bg=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:.05 green:.07 blue:.14 alpha:.88]
                                                     endingColor:[NSColor colorWithSRGBRed:.025 green:.035 blue:.08 alpha:.92]];
        [bg drawInBezierPath:pill angle:-90];
        NSBezierPath *rim=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b,0.5,0.5) xRadius:21.5 yRadius:21.5];
        rim.lineWidth=0.9;
        [[white colorWithAlphaComponent:.18] setStroke];[rim stroke];
        geminiSparkle(28,NSMidY(bounds),5.5,[accent blendedColorWithFraction:.45 ofColor:white]);
        label(message,NSMidY(bounds),NSMidX(bounds)+8,14.0,[white colorWithAlphaComponent:.96],NSFontWeightMedium);
        CGContextRestoreGState(ctx);
        return;
    }

    const double cx=290,cy=290,orbitR=162;
    double curPos=animInit?animPos:(double)state.selected;
    double selAngle=M_PI_2-curPos*2*M_PI/TargetCount;

    CGContextSaveGState(ctx);
    if(animOpen<0.999){
        double sc=0.88+0.12*animOpen;
        CGContextTranslateCTM(ctx,cx*(1.0-sc),cy*(1.0-sc));
        CGContextScaleCTM(ctx,sc,sc);
    }

    if(drawOffscreenCloud){
        CGImageRef cloudImg=renderFluidCloudImage((float)fluidTime,(float)selAngle,(float)animOpen,ar,ag,ab);
        if(cloudImg){
            CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
            CGContextDrawImage(ctx,CGRectMake(0,0,580,580),cloudImg);
            CGImageRelease(cloudImg);
        }
    }

    // Center Typography in the dense velvet heart
    [NSGraphicsContext saveGraphicsState];
    NSShadow *centerSh=[NSShadow new];
    centerSh.shadowOffset=NSMakeSize(0,-1.5);
    centerSh.shadowBlurRadius=8.0;
    centerSh.shadowColor=[[NSColor blackColor] colorWithAlphaComponent:.60];
    [centerSh set];

    geminiSparkle(cx,cy+52,7.8,[accent blendedColorWithFraction:.60 ofColor:white]);
    geminiSparkle(cx+11.5,cy+56.5,3.0,[white colorWithAlphaComponent:.88]);

    label(@"V I B E   V O I C E",cy+31,cx,9.0,[[white colorWithAlphaComponent:.66] blendedColorWithFraction:.25 ofColor:accent],NSFontWeightSemibold);
    NSString *selName=names[state.selected];
    CGFloat titleSize=selName.length>=10?23.0:27.5;
    label(selName,cy+3,cx,titleSize,[white colorWithAlphaComponent:.99],NSFontWeightBold);
    NSString *subHint=AXIsProcessTrusted()?@"旋转切换 · 按下呼叫":@"首次呼叫需授权 · 按下打开授权向导";
    NSColor *subColor=AXIsProcessTrusted()?[white colorWithAlphaComponent:.68]:[NSColor colorWithSRGBRed:1.0 green:.78 blue:.32 alpha:.95];
    label(subHint,cy-23,cx,10.8,subColor,NSFontWeightMedium);
    label(message?:@"×  取消",cy-47,cx,11.2,[[accent blendedColorWithFraction:.50 ofColor:white] colorWithAlphaComponent:.86],NSFontWeightMedium);
    if(au05BatteryPct>=0){
        NSString *bat=au05Charging?[NSString stringWithFormat:@"AU05 · 充电 %d%%",au05BatteryPct]:[NSString stringWithFormat:@"AU05 · %d%%",au05BatteryPct];
        label(bat,cy-68,cx,9.6,[white colorWithAlphaComponent:.54],NSFontWeightMedium);
    }
    [NSGraphicsContext restoreGraphicsState];

    // Six Floating App Icons with True Apple Dock Magnification
    int order[TargetCount];
    double dists[TargetCount];
    for(int i=0;i<TargetCount;i++){
        order[i]=i;
        dists[i]=fabs(wrapDist((double)i,curPos,(double)TargetCount));
    }
    for(int a=0;a<TargetCount;a++){
        for(int b=a+1;b<TargetCount;b++){
            if(dists[order[a]]<dists[order[b]]){int tmp=order[a];order[a]=order[b];order[b]=tmp;}
        }
    }
    for(int idx=0;idx<TargetCount;idx++){
        int i=order[idx];
        double dist=dists[i];
        double mag=exp(-dist*dist*1.32);
        double a=M_PI_2-i*2*M_PI/TargetCount;
        double rPos=orbitR+18.0*mag;
        double x=cx+rPos*cos(a),y=cy+rPos*sin(a);
        CGFloat iconR=25.5+19.5*mag;
        BOOL isSelected=(mag>0.72);
        CGFloat pr,pg,pb;rgbOf(colors[i],&pr,&pg,&pb);

        if(mag>0.12){
            CGContextSaveGState(ctx);
            CGContextSetBlendMode(ctx,kCGBlendModeScreen);
            drawSoftGlow(ctx,x,y+4*mag,iconR+40.0*mag, pr*0.72+0.28,pg*0.72+0.28,pb*0.72+0.28, 0.52*mag);
            CGContextRestoreGState(ctx);
        }

        [NSGraphicsContext saveGraphicsState];
        NSShadow *sh=[NSShadow new];
        sh.shadowOffset=NSMakeSize(0,-(3.5+4.5*mag));
        sh.shadowBlurRadius=10.0+16.0*mag;
        sh.shadowColor=[[NSColor blackColor] colorWithAlphaComponent:0.46+0.28*mag];
        [sh set];
        NSRect iconRect=disk(x,y+6.0*mag,iconR);
        if(i==Jarvis){
            NSRect sq=NSInsetRect(iconRect,iconR*0.10,iconR*0.10);
            [[NSBezierPath bezierPathWithRoundedRect:sq xRadius:sq.size.width*0.23 yRadius:sq.size.height*0.23] addClip];
            [(NSImage *)icons[i] drawInRect:sq fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:0.86+0.14*mag respectFlipped:YES hints:@{NSImageHintInterpolation:@(NSImageInterpolationHigh)}];
        }else{
            [(NSImage *)icons[i] drawInRect:iconRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:0.86+0.14*mag respectFlipped:YES hints:@{NSImageHintInterpolation:@(NSImageInterpolationHigh)}];
        }
        [NSGraphicsContext restoreGraphicsState];

        NSString *name=names[i];
        CGFloat fs=(name.length>=10?(10.5+2.8*mag):(11.2+3.0*mag));
        CGFloat labelY=y-(iconR+12.5+3.0*mag);
        if(mag>0.55){
            NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:fs weight:NSFontWeightSemibold]};
            NSSize ts=[name sizeWithAttributes:attrs];
            NSRect pillR=NSMakeRect(x-ts.width/2-10,labelY-ts.height/2-3.5,ts.width+20,ts.height+7);
            NSBezierPath *lp=[NSBezierPath bezierPathWithRoundedRect:pillR xRadius:pillR.size.height/2 yRadius:pillR.size.height/2];
            [[NSColor colorWithSRGBRed:.03 green:.05 blue:.12 alpha:0.48*mag] setFill];
            [lp fill];
            lp.lineWidth=0.75;
            [[white colorWithAlphaComponent:0.28*mag] setStroke];
            [lp stroke];
        }
        [NSGraphicsContext saveGraphicsState];
        NSShadow *tsh=[NSShadow new];
        tsh.shadowOffset=NSMakeSize(0,-1);
        tsh.shadowBlurRadius=5.0;
        tsh.shadowColor=[[NSColor blackColor] colorWithAlphaComponent:.78];
        [tsh set];
        label(name,labelY,x,fs,[white colorWithAlphaComponent:isSelected?.99:(.74+.22*mag)],isSelected?NSFontWeightSemibold:NSFontWeightMedium);
        [NSGraphicsContext restoreGraphicsState];
    }

    CGContextRestoreGState(ctx);
}

// Pure zero-readback GPU CAMetalLayer subview for 60fps fluid cloud rendering.
@interface CloudMetalView:NSView @end
@implementation CloudMetalView
-(instancetype)initWithFrame:(NSRect)frame{
    if((self=[super initWithFrame:frame])){
        self.wantsLayer=YES;
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    }
    return self;
}
-(CALayer *)makeBackingLayer{
    CAMetalLayer *ml=[CAMetalLayer layer];
    if(initMetalCore())ml.device=gMtlDev;
    ml.pixelFormat=MTLPixelFormatBGRA8Unorm;
    ml.framebufferOnly=YES;
    ml.opaque=NO;
    ml.backgroundColor=CGColorGetConstantColor(kCGColorClear);
    ml.presentsWithTransaction=NO;
    ml.maximumDrawableCount=3;
    ml.contentsScale=1.5;
    return ml;
}
-(void)renderFluidFrame{
    if(!state.visible||!initMetalCore())return;
    CAMetalLayer *ml=(CAMetalLayer *)self.layer;
    if(![ml isKindOfClass:CAMetalLayer.class])return;
    if(!ml.device)ml.device=gMtlDev;
    CGSize targetSz=CGSizeMake(580.0*ml.contentsScale,580.0*ml.contentsScale);
    if(ml.drawableSize.width!=targetSz.width||ml.drawableSize.height!=targetSz.height){
        ml.drawableSize=targetSz;
    }
    @autoreleasepool {
        id<CAMetalDrawable> drawable=[ml nextDrawable];
        if(!drawable)return;
        double curPos=animInit?animPos:(double)state.selected;
        double selAngle=M_PI_2-curPos*2*M_PI/TargetCount;
        CGFloat ar=0.35,ag=0.65,ab=1.0;
        rgbOf(colors[state.selected],&ar,&ag,&ab);
        CloudUniforms u={(float)fluidTime,(float)selAngle,(float)animOpen,0,(float)ar,(float)ag,(float)ab,0};
        id<MTLCommandBuffer> cb=[gMtlQueue commandBuffer];
        MTLRenderPassDescriptor *rp=[MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture=drawable.texture;
        rp.colorAttachments[0].loadAction=MTLLoadActionClear;
        rp.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
        rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc=[cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:gMtlPipe];
        [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];
        [cb presentDrawable:drawable];
        [cb commit];
    }
}
@end

// Transparent foreground overlay view: only redrawn when icons/text/selection change.
@interface DialOverlayView:NSView @end
@implementation DialOverlayView
-(instancetype)initWithFrame:(NSRect)frame{
    if((self=[super initWithFrame:frame])){
        self.wantsLayer=YES;
        self.layer.backgroundColor=CGColorGetConstantColor(kCGColorClear);
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    }
    return self;
}
-(BOOL)isOpaque{return NO;}
-(void)drawRect:(NSRect)rect{
    (void)rect;
    drawDialForeground(self.bounds,NO);
}
@end

static CloudMetalView *gCloudView=nil;
static DialOverlayView *gOverlayView=nil;

@interface Face:NSView @end
@implementation Face
-(instancetype)initWithFrame:(NSRect)frame{
    if((self=[super initWithFrame:frame])){
        self.wantsLayer=YES;
        self.layer.backgroundColor=CGColorGetConstantColor(kCGColorClear);
    }
    return self;
}
-(BOOL)isOpaque{return NO;}
-(void)ensureSubviews{
    if(!self.window)return;
    if(!gCloudView){
        gCloudView=[[CloudMetalView alloc] initWithFrame:self.bounds];
        [self addSubview:gCloudView];
    }
    if(!gOverlayView){
        gOverlayView=[[DialOverlayView alloc] initWithFrame:self.bounds];
        [self addSubview:gOverlayView];
    }
}
-(void)drawRect:(NSRect)rect{
    (void)rect;
    // Direct offscreen render path used by `--preview` (no NSWindow attached).
    if(!self.window){
        drawDialForeground(self.bounds,YES);
    }
}
@end

static NSTimer *dismiss;
static BOOL panelShowingDial=NO;
static void stopDialAnimation(void){
    [animTimer invalidate];
    animTimer=nil;
    panelShowingDial=NO;
    if(gCloudView)gCloudView.hidden=YES;
}
static void dialFrameStep(void){
    if(!state.visible||!panel.visible){stopDialAnimation();return;}
    double nowT=CACurrentMediaTime();
    double dt=(lastFrameTime>0)?(nowT-lastFrameTime):(1.0/60.0);
    if(dt<0.002)dt=0.002;
    if(dt>0.05)dt=0.05;
    lastFrameTime=nowT;

    BOOL fgMoved=NO;
    double diff=wrapDist((double)state.selected,animPos,(double)TargetCount);
    if(fabs(diff)>0.0025){
        double alpha=1.0-exp(-dt*20.0);
        animPos=fmod(animPos+diff*alpha+TargetCount*4.0,(double)TargetCount);
        fgMoved=YES;
    }else if(animPos!=(double)state.selected){
        animPos=(double)state.selected;
        fgMoved=YES;
    }
    if(animOpen<1.0){
        double aOpen=1.0-exp(-dt*24.0);
        animOpen=fmin(1.0,animOpen+(1.0-animOpen)*aOpen+0.015);
        if(animOpen>0.997)animOpen=1.0;
        fgMoved=YES;
    }
    fluidTime+=dt*1.45;
    if(fluidTime>10000.0)fluidTime-=10000.0;

    // 1. Pure GPU 60fps fluid frame (zero CPU readback!)
    [gCloudView renderFluidFrame];
    // 2. Only redraw AppKit foreground icons/text when selection/open/battery/message changed!
    if(fgMoved||overlayDirty){
        overlayDirty=NO;
        [gOverlayView setNeedsDisplay:YES];
    }
}
static void startDialAnimation(BOOL opening){
    if(!animInit){animPos=(double)state.selected;animInit=YES;}
    if(opening){animOpen=0.0;animPos=(double)state.selected;lastFrameTime=0;}
    overlayDirty=YES;
    if(gCloudView)gCloudView.hidden=NO;
    if(!animTimer){
        lastFrameTime=CACurrentMediaTime();
        // 60fps pure-GPU timer in CommonModes ONLY while dial is visible -> 0.0% idle CPU/GPU.
        animTimer=[NSTimer timerWithTimeInterval:1.0/60.0 repeats:YES block:^(NSTimer * __unused timer){
            dialFrameStep();
        }];
        [NSRunLoop.mainRunLoop addTimer:animTimer forMode:NSRunLoopCommonModes];
    }
    // Render one immediate GPU frame on open so there is zero blank first frame.
    if(opening)dialFrameStep();
}
static void showPanel(NSString *text,BOOL confirmation){
    message=text;
    [dismiss invalidate];
    if(!panel){
        panel=[[NSPanel alloc] initWithContentRect:NSZeroRect styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        panel.opaque=NO;panel.backgroundColor=NSColor.clearColor;panel.hasShadow=NO;
        panel.level=NSPopUpMenuWindowLevel;panel.ignoresMouseEvents=YES;
        panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
        panel.contentView=[Face new];
    }
    [(Face *)panel.contentView ensureSubviews];

    // FAST PATH: ONLY when the full 580x580 dial is genuinely already visible and animating!
    // Never take fast path when transitioning from a 460x56 toast or hidden window.
    BOOL dialAlreadyOpen=(panel&&panel.visible&&panelShowingDial&&
                          panel.frame.size.width>=579.0&&panel.frame.size.height>=579.0&&
                          gCloudView&&!gCloudView.hidden&&animTimer!=nil);
    if(state.visible&&dialAlreadyOpen){
        overlayDirty=YES;
        [gOverlayView setNeedsDisplay:YES];
        dismiss=[NSTimer scheduledTimerWithTimeInterval:18 repeats:NO block:^(NSTimer * __unused t){
            stopDialAnimation();
            if(state.visible){state.visible=NO;state.selected=state.last;}
            [panel orderOut:nil];
        }];
        return;
    }

    NSScreen *scr=NSScreen.mainScreen?:NSScreen.screens.firstObject;
    NSRect r=scr?scr.frame:NSMakeRect(0,0,1440,900);
    CGFloat w=state.visible?580:(confirmation?580:460),h=state.visible?580:56;
    [panel setFrame:NSMakeRect(NSMidX(r)-w/2,state.visible?NSMidY(r)-290:NSMaxY(r)-134,w,h) display:NO];
    [panel layoutIfNeeded];
    if(state.visible){
        if(gCloudView){gCloudView.frame=NSMakeRect(0,0,580,580);gCloudView.hidden=NO;}
        if(gOverlayView){gOverlayView.frame=NSMakeRect(0,0,580,580);[gOverlayView setNeedsDisplay:YES];}
        [panel orderFrontRegardless];
        startDialAnimation(YES);
        panelShowingDial=(panel.visible&&animTimer!=nil);
        [gOverlayView displayIfNeeded];
    }else{
        stopDialAnimation();
        if(gOverlayView){gOverlayView.frame=NSMakeRect(0,0,w,h);[gOverlayView setNeedsDisplay:YES];}
        [panel orderFrontRegardless];
    }
    dismiss=[NSTimer scheduledTimerWithTimeInterval:state.visible?18:(confirmation?5:2.4) repeats:NO block:^(NSTimer * __unused t){
        stopDialAnimation();
        if(state.visible){state.visible=NO;state.selected=state.last;}
        [panel orderOut:nil];
    }];
}
static void display(NSString *text){showPanel(text,NO);}
