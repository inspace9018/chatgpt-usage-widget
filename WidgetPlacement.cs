using System;
namespace UsageWidget {
  public static class Sizing {
    static double Limit(double v,double low,double high,double fallback) {
      return double.IsNaN(v)||double.IsInfinity(v)?fallback:Math.Max(low,Math.Min(high,v));
    }
    public static double CompactWidth(double v) {return Limit(v,240,640,270);}
    public static double DetailWidth(double v) {return Limit(v,420,960,480);}
    public static double DetailHeight(double v) {return Limit(v,292,640,292);}
  }
  public class Box {
    public double Left,Top,Width,Height;
    public double Right { get { return Left+Width; } }
    public double Bottom { get { return Top+Height; } }
    public Box(double l,double t,double w,double h) { Left=l;Top=t;Width=w;Height=h; }
  }
  public class DockAnchor {
    public string Edge; public double Position;
    public DockAnchor(string edge,double position) { Edge=edge;Position=position; }
  }
  public class RelativeAnchor {
    public double X,Y;
    public RelativeAnchor(double x,double y) { X=x;Y=y; }
  }
  public class HoverBox : Box {
    public string Direction;
    public HoverBox(double l,double t,double w,double h,string direction):base(l,t,w,h) {Direction=direction;}
  }
  public static class Placement {
    static double Clamp(double v,double a,double b) {return Math.Max(a,Math.Min(Math.Max(a,b),v));}
    public static Box Intersect(Box a,Box b) {
      double l=Math.Max(a.Left,b.Left),t=Math.Max(a.Top,b.Top);
      return new Box(l,t,Math.Max(0,Math.Min(a.Right,b.Right)-l),Math.Max(0,Math.Min(a.Bottom,b.Bottom)-t));
    }
    public static Box Fit(Box b,Box area) {
      return new Box(Clamp(b.Left,area.Left,area.Right-b.Width),Clamp(b.Top,area.Top,area.Bottom-b.Height),b.Width,b.Height);
    }
    public static Box Free(Box host,double w,double h,double x,double y,double gap) {
      return Fit(new Box(host.Left+gap+Clamp(x,0,1)*Math.Max(0,host.Width-2*gap-w),
        host.Top+gap+Clamp(y,0,1)*Math.Max(0,host.Height-2*gap-h),w,h),host);
    }
    public static RelativeAnchor InferFree(Box host,Box widget,double gap) {
      return new RelativeAnchor(Clamp((widget.Left-host.Left-gap)/Math.Max(1,host.Width-2*gap-widget.Width),0,1),
        Clamp((widget.Top-host.Top-gap)/Math.Max(1,host.Height-2*gap-widget.Height),0,1));
    }
    public static Box KeepPointer(Box box,Box area,double x,double y) {
      return Fit(new Box(Clamp(box.Left,x+2-box.Width,x-2),Clamp(box.Top,y+2-box.Height,y-2),box.Width,box.Height),area);
    }
    public static DockAnchor Infer(Box host,Box widget) {
      double[] distance={Math.Abs(widget.Left-host.Left),Math.Abs(host.Right-widget.Right),Math.Abs(widget.Top-host.Top),Math.Abs(host.Bottom-widget.Bottom)};
      string[] edges={"left","right","top","bottom"};int best=0;
      for(int i=1;i<4;i++)if(distance[i]<distance[best])best=i;
      double p=best<2?(widget.Top-host.Top)/Math.Max(1,host.Height-widget.Height):(widget.Left-host.Left)/Math.Max(1,host.Width-widget.Width);
      return new DockAnchor(edges[best],Clamp(p,0,1));
    }
    public static Box Dock(Box host,double w,double h,string edge,double position,double gap) {
      double x=host.Left+gap,y=host.Top+gap,p=Clamp(position,0,1);
      if(edge=="left"||edge=="right") {
        if(edge=="right")x=host.Right-gap-w;
        y=host.Top+gap+p*Math.Max(0,host.Height-2*gap-h);
      } else {
        if(edge=="bottom")y=host.Bottom-gap-h;
        x=host.Left+gap+p*Math.Max(0,host.Width-2*gap-w);
      }
      return Fit(new Box(x,y,w,h),host);
    }
    public static HoverBox Hover(Box host,Box work,Box widget,double wantedWidth,double wantedHeight,string edge) {
      Box safe=Intersect(host,work);
      if(safe.Width<1 || safe.Height<1)safe=work;
      // Keep a small inner inset, but never shrink below the available viewport.
      double inset=Math.Min(6,Math.Min(safe.Width,safe.Height)/20);
      safe=new Box(safe.Left+inset,safe.Top+inset,safe.Width-2*inset,safe.Height-2*inset);
      double scale=Math.Min(1,Math.Min(safe.Width/wantedWidth,safe.Height/wantedHeight));
      double w=wantedWidth*scale,h=wantedHeight*scale;
      string[] order;
      switch(edge) {
        case "left":order=new[]{"right","left","down","up"};break;
        case "right":order=new[]{"left","right","down","up"};break;
        case "bottom":order=new[]{"up","down","right","left"};break;
        default:order=new[]{"down","up","right","left"};break;
      }
      string chosen=order[0];
      foreach(string d in order) {
        double available=d=="left"?widget.Right-safe.Left:d=="right"?safe.Right-widget.Left:d=="up"?widget.Bottom-safe.Top:safe.Bottom-widget.Top;
        if(available>=(d=="left"||d=="right"?w:h)) {chosen=d;break;}
      }
      double x=widget.Left+(widget.Width-w)/2,y=widget.Top;
      if(chosen=="left")x=widget.Right-w;
      if(chosen=="right")x=widget.Left;
      if(chosen=="up")y=widget.Bottom-h;
      Box fit=Fit(new Box(x,y,w,h),safe);
      return new HoverBox(fit.Left,fit.Top,fit.Width,fit.Height,chosen);
    }
  }
}
