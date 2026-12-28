/* MediaPlayer now-playing info center, artwork, and remote command center. */
#import <MediaPlayer/MediaPlayer.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); return 1; } } while (0)

@interface MPRemoteCommand (Testing)
- (NSUInteger)_bn_targetCount;
- (MPRemoteCommandHandlerStatus)_bn_invokeWithEvent:(nullable MPRemoteCommandEvent *)event;
@end

static int g_deallocs;
@interface TestMediaTarget : NSObject
@property int calls;
- (MPRemoteCommandHandlerStatus)onPlay:(MPRemoteCommandEvent *)event;
@end
@implementation TestMediaTarget
- (MPRemoteCommandHandlerStatus)onPlay:(MPRemoteCommandEvent *)event {
    if (!event || !event.command) return MPRemoteCommandHandlerStatusCommandFailed;
    _calls++;
    return MPRemoteCommandHandlerStatusSuccess;
}
- (void)dealloc { g_deallocs++; }
@end

int main(void) {
    @autoreleasepool {
        /* MPNowPlayingInfoCenter singleton, copy semantics, playbackState */
        MPNowPlayingInfoCenter *mp = [MPNowPlayingInfoCenter defaultCenter];
        CHECK(mp && mp == [MPNowPlayingInfoCenter defaultCenter]);
        NSMutableDictionary *data = [@{
            MPMediaItemPropertyTitle: @"Track One",
            MPMediaItemPropertyArtist: @"Composer",
            MPMediaItemPropertyAlbumTitle: @"Album",
            MPMediaItemPropertyPlaybackDuration: @180,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: @10,
            MPNowPlayingInfoPropertyPlaybackProgress: @0.5,
            MPNowPlayingInfoPropertyPlaybackRate: @1.0,
            MPNowPlayingInfoPropertyIsLiveStream: @NO,
        } mutableCopy];
        mp.nowPlayingInfo = data;
        data[MPMediaItemPropertyTitle] = @"Mutated";
        CHECK([mp.nowPlayingInfo[MPMediaItemPropertyTitle] isEqual:@"Track One"]);
        CHECK([mp.nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] isEqual:@10]);
        CHECK([mp.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackProgress] isEqual:@0.5]);
        mp.playbackState = MPNowPlayingPlaybackStatePaused;
        CHECK(mp.playbackState == MPNowPlayingPlaybackStatePaused);
        mp.nowPlayingInfo = nil;
        CHECK(mp.nowPlayingInfo == nil);

        /* MPMediaItemArtwork */
        MPMediaItemArtwork *art = [[MPMediaItemArtwork alloc] initWithBoundsSize:NSMakeSize(10, 10)
            requestHandler:^NSImage *(NSSize size) { return [[NSImage alloc] initWithSize:size]; }];
        CHECK(art && NSEqualSizes(art.boundsSize, NSMakeSize(10, 10)));
        CHECK(NSEqualSizes([art imageWithSize:NSMakeSize(4, 4)].size, NSMakeSize(4, 4)));
        NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(12, 8)];
        MPMediaItemArtwork *imgArt = [[MPMediaItemArtwork alloc] initWithImage:img];
        CHECK(imgArt && NSEqualSizes(imgArt.boundsSize, NSMakeSize(12, 8)));
        CHECK([imgArt imageWithSize:NSMakeSize(12, 8)] == img);
        CHECK(NSEqualSizes([imgArt imageWithSize:NSMakeSize(6, 4)].size, NSMakeSize(6, 4)));

        /* MPRemoteCommandCenter & MPRemoteCommand ARC safety */
        MPRemoteCommandCenter *cc = [MPRemoteCommandCenter sharedCommandCenter];
        CHECK(cc && cc == [MPRemoteCommandCenter sharedCommandCenter]);
        CHECK(cc.playCommand.enabled && cc.pauseCommand.enabled && cc.togglePlayPauseCommand.enabled);
        CHECK(cc.changePlaybackPositionCommand && cc.skipForwardCommand && cc.skipBackwardCommand);

        /* Block handler add/invoke/remove */
        __block int blockCalls = 0;
        id token = [cc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
            if (ev.command != cc.pauseCommand) return MPRemoteCommandHandlerStatusCommandFailed;
            blockCalls++;
            return MPRemoteCommandHandlerStatusSuccess;
        }];
        CHECK(token != nil);
        CHECK([cc.pauseCommand _bn_invokeWithEvent:nil] == MPRemoteCommandHandlerStatusSuccess);
        CHECK(blockCalls == 1);
        [cc.pauseCommand removeTarget:token];
        CHECK([cc.pauseCommand _bn_targetCount] == 0);
        CHECK([cc.pauseCommand _bn_invokeWithEvent:nil] == MPRemoteCommandHandlerStatusCommandFailed);

        /* Target-action does not retain target (no retain cycle with singleton) */
        @autoreleasepool {
            TestMediaTarget *t = [TestMediaTarget new];
            [cc.playCommand addTarget:t action:@selector(onPlay:)];
            [cc.playCommand addTarget:t action:@selector(onPlay:)]; /* deduplicated */
            CHECK([cc.playCommand _bn_targetCount] == 1);
            CHECK([cc.playCommand _bn_invokeWithEvent:nil] == MPRemoteCommandHandlerStatusSuccess);
            CHECK(t.calls == 1);
        }
        CHECK(g_deallocs == 1);
        CHECK([cc.playCommand _bn_targetCount] == 0);

        /* Properties on specialized command subclasses */
        cc.skipForwardCommand.preferredIntervals = @[@30];
        CHECK([cc.skipForwardCommand.preferredIntervals isEqual:@[@30]]);
        cc.changePlaybackRateCommand.supportedPlaybackRates = @[@0.5, @1.0, @2.0];
        CHECK(cc.changePlaybackRateCommand.supportedPlaybackRates.count == 3);
        cc.changeRepeatModeCommand.currentRepeatType = MPRepeatTypeAll;
        CHECK(cc.changeRepeatModeCommand.currentRepeatType == MPRepeatTypeAll);
        cc.changeShuffleModeCommand.currentShuffleType = MPShuffleTypeItems;
        CHECK(cc.changeShuffleModeCommand.currentShuffleType == MPShuffleTypeItems);
    }
    puts("nowplaying ok");
    return 0;
}
