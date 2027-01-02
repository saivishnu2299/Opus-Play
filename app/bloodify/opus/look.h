// How what stands outside the window looks while the window is ours.
#pragma once
#import <Foundation/Foundation.h>
#include <stdbool.h>
#include <stdint.h>

enum { OP_LINE = 240, OP_BLUE = 0x2548d8, OP_PAPER = 0xf3f4f2 };
/// The record's colour, and the song's line: how loud each part of it is.
typedef struct { bool on; uint32_t ground; int n; uint8_t line[OP_LINE]; unsigned rev; } OpLook;
extern OpLook op_look;

void op_mini_dress(void);                            // opus/mini.h
NSArray *op_film_look(void);
NSString *op_film(void);
void bl_video_tell(NSString *name, NSArray *args);   // mac/video.m
