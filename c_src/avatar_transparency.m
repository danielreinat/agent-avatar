#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include "erl_nif.h"
#include <math.h>
#include <unistd.h>

static const void *AvatarHitControllerKey = &AvatarHitControllerKey;

static BOOL point_in_rect(CGFloat x, CGFloat y, CGFloat left, CGFloat top,
                          CGFloat width, CGFloat height) {
  return x >= left && x <= left + width && y >= top && y <= top + height;
}

static BOOL point_in_triangle(CGFloat x, CGFloat y, NSPoint a, NSPoint b,
                              NSPoint c) {
  CGFloat denominator =
      ((b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y));
  CGFloat alpha = ((b.y - c.y) * (x - c.x) +
                   (c.x - b.x) * (y - c.y)) /
                  denominator;
  CGFloat beta = ((c.y - a.y) * (x - c.x) +
                  (a.x - c.x) * (y - c.y)) /
                 denominator;
  CGFloat gamma = 1.0 - alpha - beta;
  return alpha >= 0 && beta >= 0 && gamma >= 0;
}

// Companion scale and its fixed point, the spot where the robot stands. Must
// match `--avatar-scale` in app.css and AgentAvatar.AvatarGeometry.
static const CGFloat kAvatarScale = 0.7;
static const CGFloat kAvatarAnchorX = 130.0;
static const CGFloat kAvatarAnchorY = 268.0;

static BOOL avatar_hit_test(CGFloat window_x, CGFloat window_y, BOOL claude,
                            BOOL bubble_visible) {
  // Every shape below is written in the unscaled design space, so the incoming
  // point is mapped back into it instead of scaling each coordinate.
  CGFloat x = kAvatarAnchorX + (window_x - kAvatarAnchorX) / kAvatarScale;
  CGFloat y = kAvatarAnchorY + (window_y - kAvatarAnchorY) / kAvatarScale;

  if (bubble_visible) {
    CGFloat bubble_x = claude ? 28 : 8;
    if (point_in_rect(x, y, bubble_x, 5, 224, 118) ||
        point_in_triangle(x, y, NSMakePoint(115, 108),
                          NSMakePoint(145, 108), NSMakePoint(130, 138))) {
      return YES;
    }
  }

  // Retro robot silhouette. Coordinates use the same top-left 260x270 space
  // as the WKWebView and deliberately exclude every transparent corner.
  if (point_in_rect(x, y, 123, 111, 14, 14) ||
      point_in_rect(x, y, 126, 114, 8, 20) ||
      point_in_rect(x, y, 76, 147, 15, 27) ||
      point_in_rect(x, y, 169, 147, 15, 27) ||
      point_in_rect(x, y, 84, 138, 92, 44) ||
      point_in_rect(x, y, 89, 133, 82, 55) ||
      point_in_rect(x, y, 96, 129, 68, 63) ||
      point_in_rect(x, y, 107, 191, 46, 34) ||
      point_in_rect(x, y, 106, 219, 22, 17) ||
      point_in_rect(x, y, 132, 219, 22, 17) ||
      point_in_rect(x, y, 99, 236, 62, 17) ||
      point_in_rect(x, y, 74, 253, 112, 17) ||
      point_in_triangle(x, y, NSMakePoint(92, 193), NSMakePoint(109, 193),
                        NSMakePoint(83, 226)) ||
      point_in_triangle(x, y, NSMakePoint(151, 193), NSMakePoint(168, 193),
                        NSMakePoint(177, 226))) {
    return YES;
  }

  return NO;
}

@interface AvatarHitController : NSObject
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic) BOOL claude;
@property(nonatomic) BOOL bubbleVisible;
@property(nonatomic) BOOL dragActive;
@property(nonatomic) BOOL trackingPress;
@property(nonatomic) BOOL movedDuringPress;
@property(nonatomic) NSPoint pressLocation;
@property(nonatomic, strong) NSRunningApplication *lastExternalApplication;
@property(nonatomic, strong) NSTimer *timer;
- (void)refresh;
@end

@implementation AvatarHitController
- (void)refresh {
  NSWindow *window = self.window;
  if (window == nil) {
    [self.timer invalidate];
    self.timer = nil;
    return;
  }

  // NSWindow and NSEvent share the same global bottom-left coordinate space.
  // Calculating from the native frame avoids WKWebView/wx flipped-coordinate
  // conversions, which can differ when the window sits on another display.
  NSRect frame = window.frame;
  NSPoint mouse = NSEvent.mouseLocation;
  CGFloat local_x = mouse.x - NSMinX(frame);
  CGFloat top_y = NSMaxY(frame) - mouse.y;
  BOOL inside_window = local_x >= 0 && local_x <= NSWidth(frame) &&
                       top_y >= 0 && top_y <= NSHeight(frame);
  BOOL inside = inside_window &&
                avatar_hit_test(local_x, top_y, self.claude,
                                self.bubbleVisible);
  BOOL primary_button_down = (NSEvent.pressedMouseButtons & 1) != 0;

  NSRunningApplication *frontmost =
      NSWorkspace.sharedWorkspace.frontmostApplication;
  NSRunningApplication *current = NSRunningApplication.currentApplication;

  if (frontmost != nil &&
      frontmost.processIdentifier != current.processIdentifier) {
    self.lastExternalApplication = frontmost;
  }

  if (primary_button_down && !self.trackingPress && inside) {
    self.trackingPress = YES;
    self.movedDuringPress = NO;
    self.pressLocation = mouse;
    self.dragActive = YES;
  }

  if (primary_button_down && self.trackingPress) {
    CGFloat dx = mouse.x - self.pressLocation.x;
    CGFloat dy = mouse.y - self.pressLocation.y;

    if (hypot(dx, dy) >= 4.0) {
      self.movedDuringPress = YES;
    }
  }

  if (!primary_button_down && self.trackingPress) {
    BOOL should_restore_focus = self.movedDuringPress;
    NSRunningApplication *application = self.lastExternalApplication;

    self.trackingPress = NO;
    self.movedDuringPress = NO;
    self.dragActive = NO;

    if (should_restore_focus && application != nil &&
        !application.terminated) {
      // Let WebKit consume pointerup and suppress the click before returning
      // to the exact application/window the user was working in.
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                   (int64_t)(80 * NSEC_PER_MSEC)),
                     dispatch_get_main_queue(), ^{
        if (@available(macOS 14.0, *)) {
          [NSApp yieldActivationToApplication:application];
          [application
              activateFromApplication:NSRunningApplication.currentApplication
                               options:NSApplicationActivateAllWindows];
        } else {
          [application activateWithOptions:NSApplicationActivateAllWindows];
        }
      });
    }
  }

  // NSWindow shape is only a visual clip on some macOS/wx combinations.
  // ignoresMouseEvents changes the actual WindowServer hit-testing, allowing
  // clicks and scrolling to reach the application underneath immediately.
  window.ignoresMouseEvents = !(inside || self.dragActive);
}
@end

static BOOL avatar_accepts_first_mouse(id self, SEL command, NSEvent *event) {
  (void)self;
  (void)command;
  (void)event;
  return YES;
}

static void enable_first_mouse(NSView *view) {
  SEL selector = @selector(acceptsFirstMouse:);
  Class view_class = object_getClass(view);
  Method inherited = class_getInstanceMethod(view_class, selector);
  const char *types = inherited ? method_getTypeEncoding(inherited) : "c@:@";

  class_replaceMethod(view_class, selector, (IMP)avatar_accepts_first_mouse,
                      types);

  for (NSView *subview in view.subviews) {
    enable_first_mouse(subview);
  }
}

static void clear_view(NSView *view) {
  view.wantsLayer = YES;
  view.layer.backgroundColor = NSColor.clearColor.CGColor;

  if ([view isKindOfClass:[WKWebView class]]) {
    WKWebView *webview = (WKWebView *)view;

    if (@available(macOS 10.15, *)) {
      webview.underPageBackgroundColor = NSColor.clearColor;
    }

    @try {
      [webview setValue:@NO forKey:@"drawsBackground"];
    } @catch (NSException *exception) {
      (void)exception;
    }
  }

  for (NSView *subview in view.subviews) {
    clear_view(subview);
  }
}

static ERL_NIF_TERM make_transparent(ErlNifEnv *env, int argc,
                                     const ERL_NIF_TERM argv[]) {
  ErlNifUInt64 raw_handle;

  if (argc != 1 || !enif_get_uint64(env, argv[0], &raw_handle)) {
    return enif_make_badarg(env);
  }

  NSView *view = (__bridge NSView *)(void *)(uintptr_t)raw_handle;

  void (^apply_transparency)(void) = ^{
    clear_view(view);
    enable_first_mouse(view);

    NSWindow *window = view.window;
    window.opaque = NO;
    window.backgroundColor = NSColor.clearColor;
    window.hasShadow = NO;
    window.acceptsMouseMovedEvents = YES;
  };

  if (NSThread.isMainThread) {
    apply_transparency();
  } else {
    dispatch_sync(dispatch_get_main_queue(), apply_transparency);
  }

  return enif_make_atom(env, "ok");
}

static ERL_NIF_TERM configure_hit_testing(ErlNifEnv *env, int argc,
                                          const ERL_NIF_TERM argv[]) {
  ErlNifUInt64 raw_handle;
  ErlNifBinary provider;
  int bubble_visible;

  if (argc != 3 || !enif_get_uint64(env, argv[0], &raw_handle) ||
      !enif_inspect_binary(env, argv[1], &provider) ||
      !enif_is_atom(env, argv[2])) {
    return enif_make_badarg(env);
  }

  if (enif_is_identical(argv[2], enif_make_atom(env, "true"))) {
    bubble_visible = 1;
  } else if (enif_is_identical(argv[2], enif_make_atom(env, "false"))) {
    bubble_visible = 0;
  } else {
    return enif_make_badarg(env);
  }

  NSView *view = (__bridge NSView *)(void *)(uintptr_t)raw_handle;
  BOOL is_claude = provider.size == 6 &&
                   memcmp(provider.data, "claude", provider.size) == 0;

  void (^configure)(void) = ^{
    NSWindow *window = view.window;
    if (window == nil) {
      return;
    }

    AvatarHitController *controller =
        objc_getAssociatedObject(window, AvatarHitControllerKey);

    if (controller == nil) {
      controller = [AvatarHitController new];
      controller.window = window;
      controller.timer = [NSTimer timerWithTimeInterval:1.0 / 60.0
                                                 target:controller
                                               selector:@selector(refresh)
                                               userInfo:nil
                                                repeats:YES];
      [[NSRunLoop mainRunLoop] addTimer:controller.timer
                                forMode:NSRunLoopCommonModes];
      objc_setAssociatedObject(window, AvatarHitControllerKey, controller,
                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    controller.claude = is_claude;
    controller.bubbleVisible = bubble_visible == 1;
    [controller refresh];
  };

  if (NSThread.isMainThread) {
    configure();
  } else {
    dispatch_sync(dispatch_get_main_queue(), configure);
  }

  return enif_make_atom(env, "ok");
}

static ERL_NIF_TERM loaded(ErlNifEnv *env, int argc,
                           const ERL_NIF_TERM argv[]) {
  (void)argc;
  (void)argv;
  return enif_make_atom(env, "true");
}

static ERL_NIF_TERM set_application_icon(ErlNifEnv *env, int argc,
                                         const ERL_NIF_TERM argv[]) {
  ErlNifBinary path;

  if (argc != 1 || !enif_inspect_binary(env, argv[0], &path)) {
    return enif_make_badarg(env);
  }

  NSString *icon_path =
      [[NSString alloc] initWithBytes:path.data
                              length:path.size
                            encoding:NSUTF8StringEncoding];
  __block BOOL loaded = NO;

  void (^apply_icon)(void) = ^{
    NSImage *icon = [[NSImage alloc] initWithContentsOfFile:icon_path];

    if (icon != nil) {
      NSApp.applicationIconImage = icon;
      loaded = YES;
    }
  };

  if (NSThread.isMainThread) {
    apply_icon();
  } else {
    dispatch_sync(dispatch_get_main_queue(), apply_icon);
  }

  return enif_make_atom(env, loaded ? "ok" : "error");
}

static ERL_NIF_TERM activate_application(ErlNifEnv *env, int argc,
                                         const ERL_NIF_TERM argv[]) {
  (void)argv;

  if (argc != 0) {
    return enif_make_badarg(env);
  }

  void (^activate)(void) = ^{
    if (@available(macOS 14.0, *)) {
      [NSApp activate];
    } else {
      [NSApp activateIgnoringOtherApps:YES];
    }
  };

  if (NSThread.isMainThread) {
    activate();
  } else {
    dispatch_sync(dispatch_get_main_queue(), activate);
  }

  return enif_make_atom(env, "ok");
}

static ERL_NIF_TERM quit_application(ErlNifEnv *env, int argc,
                                     const ERL_NIF_TERM argv[]) {
  (void)env;
  (void)argv;

  if (argc != 0) {
    return enif_make_badarg(env);
  }

  // wxWidgets may dereference already-released top-level windows during the
  // normal BEAM shutdown sequence on macOS. _exit avoids that unsafe cleanup
  // phase and still reports a successful application exit to launchd.
  _exit(0);
}

static ERL_NIF_TERM activate_iterm(ErlNifEnv *env, int argc,
                                   const ERL_NIF_TERM argv[]) {
  (void)argv;

  if (argc != 0) {
    return enif_make_badarg(env);
  }

  __block BOOL activated = NO;

  void (^activate)(void) = ^{
    NSArray<NSRunningApplication *> *applications =
        [NSRunningApplication
            runningApplicationsWithBundleIdentifier:@"com.googlecode.iterm2"];

    NSRunningApplication *iterm = applications.firstObject;
    if (iterm != nil) {
      if (@available(macOS 14.0, *)) {
        [NSApp yieldActivationToApplication:iterm];
        activated = [iterm
            activateFromApplication:NSRunningApplication.currentApplication
                             options:NSApplicationActivateAllWindows];
      } else {
        activated =
            [iterm activateWithOptions:NSApplicationActivateAllWindows];
      }
    }
  };

  if (NSThread.isMainThread) {
    activate();
  } else {
    dispatch_sync(dispatch_get_main_queue(), activate);
  }

  return enif_make_atom(env, activated ? "ok" : "error");
}

static ErlNifFunc nif_functions[] = {
    {"make_transparent", 1, make_transparent, ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"configure_hit_testing", 3, configure_hit_testing,
     ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"set_application_icon", 1, set_application_icon,
     ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"activate_application", 0, activate_application,
     ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"quit_application", 0, quit_application, ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"activate_iterm", 0, activate_iterm, ERL_NIF_DIRTY_JOB_IO_BOUND},
    {"loaded?", 0, loaded}};

ERL_NIF_INIT(Elixir.AgentAvatar.MacTransparency, nif_functions, NULL, NULL,
             NULL, NULL)
