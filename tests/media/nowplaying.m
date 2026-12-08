/* Playback updates in the VLC Cocoa interface use MediaPlayer metadata. */
#import <MediaPlayer/MediaPlayer.h>

int main(void) {
    @autoreleasepool {
        MPNowPlayingInfoCenter *mp = [MPNowPlayingInfoCenter defaultCenter];
        if (mp != [MPNowPlayingInfoCenter defaultCenter]) return 1;
        NSMutableDictionary *data = [@{MPMediaItemPropertyTitle: @"Clip",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: @10,
            MPNowPlayingInfoPropertyPlaybackProgress: @0.5} mutableCopy];
        mp.nowPlayingInfo = data;
        data[MPMediaItemPropertyTitle] = @"Unrelated";
        if (![mp.nowPlayingInfo[MPMediaItemPropertyTitle] isEqual:@"Clip"] ||
            ![mp.nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] isEqual:@10] ||
            ![mp.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackProgress] isEqual:@0.5]) return 2;
        mp.playbackState = MPNowPlayingPlaybackStatePaused;
        if (mp.playbackState != MPNowPlayingPlaybackStatePaused) return 3;
        mp.nowPlayingInfo = nil;
        if (mp.nowPlayingInfo) return 4;

        MPMediaItemArtwork *art = [[MPMediaItemArtwork alloc] initWithBoundsSize:NSMakeSize(10, 10)
            requestHandler:^NSImage *(NSSize size) { return [[NSImage alloc] initWithSize:size]; }];
        if (!NSEqualSizes(art.boundsSize, NSMakeSize(10, 10)) ||
            !NSEqualSizes([art imageWithSize:NSMakeSize(4, 4)].size, NSMakeSize(4, 4))) return 5;
    }
    return 0;
}
