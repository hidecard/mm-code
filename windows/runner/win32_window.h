#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// A class abstraction for a high DPI-aware Win32 Window. Intended to be
// inherited from by classes that wish to specialize with custom
// rendering and input handling
class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  // Creates a win32 window with |title|, at |origin| and |size|.
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // Show the current window.
  bool Show();

  // Release OS resources associated with window.
  void Destroy();

  // Inserts |content| into the window tree.
  void SetChildContent(HWND content);

  // Returns the backing HWND for this window.
  HWND GetHandle();

  // Sets whether the window should quit the application when closed.
  void SetQuitOnClose(bool quit_on_close);

  // Returns the size of the client area of the window.
  RECT GetClientArea();

 protected:
  // Processes and route messages to the appropriate handlers. The message
  // handler is the callback used by the windows message loop, where it is
  // expected to handle window messages.
  virtual LRESULT MessageHandler(HWND window, UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // Called when window is created. Return true if creation succeeded.
  virtual bool OnCreate();

  // Called when window is destroyed.
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  // Windows message callback for the window.
  static LRESULT CALLBACK WndProc(HWND const window, UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  // Retrieves a class instance pointer for the window.
  static Win32Window* GetThisFromHandle(HWND const window) noexcept;

  // Update the window frame's theme to match the system theme.
  static void UpdateTheme(HWND const window);

  bool quit_on_close_ = false;

  // Window handle for top level window.
  HWND window_handle_ = nullptr;

  // Window handle for child content.
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
