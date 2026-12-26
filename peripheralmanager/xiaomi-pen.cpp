/*
 * Copyright (C) 2023 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <iostream>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ioctl.h>

#define SET_CUR_VALUE 0
#define TOUCH_PEN_MODE 20
#define TOUCH_MAGIC 't'
#define TOUCH_IOC_SETMODE _IO(TOUCH_MAGIC, SET_CUR_VALUE)
#define TOUCH_DEV_PATH "/dev/xiaomi-touch"
#define TOUCH_BUF_SIZE 256

int main(int argc, char **argv) {
    if(argc != 2) {
        fprintf(stderr, "Usage: %s <value>\n", argv[0]);
        return -1;
    }
    int fd = open(TOUCH_DEV_PATH, O_RDWR);
    if (fd < 0) {
        perror("Failed to open " TOUCH_DEV_PATH);
        return -1;
    }
    // The driver copies its whole buffer in and back out again
    int arg[TOUCH_BUF_SIZE] = {TOUCH_PEN_MODE, atoi(argv[1])};
    ioctl(fd, TOUCH_IOC_SETMODE, &arg);
    close(fd);
}
