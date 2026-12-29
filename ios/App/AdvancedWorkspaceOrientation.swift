import Foundation
import SwiftUI
import UIKit

/// Window-scoped orientation policy. Never emulate orientation with a transform
/// or private UIDevice KVC. iPad multitasking/device restrictions may refuse
/// geometry changes; the workspace remains honest and responsive.
@MainActor
final class AdvancedWorkspaceOrientationDelegate:NSObject,UIApplicationDelegate {
    private static let landscapeWindows=NSHashTable<UIWindow>.weakObjects()

    func application(_ application:UIApplication,didFinishLaunchingWithOptions launchOptions:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool{
        PaperReminderService.bootstrap()
        return true
    }

    func application(_ application:UIApplication,supportedInterfaceOrientationsFor window:UIWindow?)->UIInterfaceOrientationMask{
        guard let window=window else{return .portrait}
        return Self.landscapeWindows.contains(window) ? .landscape : .portrait
    }

    static func setAdvanced(_ active:Bool,window:UIWindow){
        let already=landscapeWindows.contains(window)
        guard active != already else{return}
        if active{landscapeWindows.add(window)}else{landscapeWindows.remove(window)}
        let mask:UIInterfaceOrientationMask=active ? .landscape : .portrait
        if let root=window.rootViewController{
            root.setNeedsUpdateOfSupportedInterfaceOrientations()
            var presented=root.presentedViewController
            while let vc=presented{
                vc.setNeedsUpdateOfSupportedInterfaceOrientations()
                presented=vc.presentedViewController
            }
        }
        // Supported iOS 16 scene API. The actual configuration (not success of
        // the requested mask) determines the native workspace layout.
        window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations:mask)){_ in
            // Geometry may be restricted; the visible workspace can report
            // a rotate/wider-window requirement and keep its Back action.
        }
    }
}

/** Mount once in the existing DrawingStudioView background. */
struct AdvancedWorkspaceOrientationEffect:UIViewControllerRepresentable {
    let active:Bool
    init(active:Bool){self.active=active}

    final class Controller:UIViewController {
        private weak var registeredWindow:UIWindow?
        private var registeredActive=false
        var wantsLandscape=false
        override func viewDidLoad(){super.viewDidLoad();view.backgroundColor = .clear;view.isUserInteractionEnabled=false}
        override func viewDidAppear(_ animated:Bool){super.viewDidAppear(animated);synchronize()}
        override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();synchronize()}
        func synchronize(){
            guard let window=viewIfLoaded?.window else{return}
            if registeredWindow !== window{
                restore()
                registeredWindow=window
            }
            if wantsLandscape != registeredActive{
                registeredActive=wantsLandscape
                AdvancedWorkspaceOrientationDelegate.setAdvanced(wantsLandscape,window:window)
            }
        }
        func restore(){
            if registeredActive,let window=registeredWindow {
                AdvancedWorkspaceOrientationDelegate.setAdvanced(false,window:window)
            }
            registeredActive=false
            registeredWindow=nil
        }
    }
    func makeUIViewController(context:Context)->Controller {
        let controller=Controller();controller.wantsLandscape=active;return controller
    }
    func updateUIViewController(_ controller:Controller,context:Context){
        controller.wantsLandscape=active;controller.synchronize()
    }
    static func dismantleUIViewController(_ controller:Controller,coordinator:()) {
        controller.restore()
    }
}
